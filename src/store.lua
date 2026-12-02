-- 基于 fskv 的持久化存储：运行时配置 + 断网短信队列 + 统计数据
local config = require("config")

local store = {}

local kv_ready = false
local mem_cfg = {}
local mem_queue = {}
local mem_stats = {
    rx = 0,
    tx = 0,
    fail = 0,
    last_hb_day = "",
}

local KEY_META = "sms_q_meta"
local KEY_PREFIX = "sq_"

local function kv_get(key, default)
    if kv_ready then
        local ok, val = pcall(fskv.get, key)
        if ok and val ~= nil then
            return val
        end
    end
    if mem_cfg[key] ~= nil then
        return mem_cfg[key]
    end
    return default
end

local function kv_set(key, val)
    mem_cfg[key] = val
    if kv_ready then
        local ok, err = pcall(fskv.set, key, val)
        if not ok then
            log.warn("store", "fskv.set failed", key, err)
            return false
        end
        return true
    end
    return true
end

local function kv_del(key)
    mem_cfg[key] = nil
    if kv_ready then
        pcall(fskv.del, key)
    end
end

local function load_meta()
    local raw = kv_get(KEY_META, nil)
    if type(raw) == "string" and #raw > 0 then
        local ok, t = pcall(json.decode, raw)
        if ok and type(t) == "table" and type(t.head) == "number" and type(t.tail) == "number" then
            return t
        end
    end
    return { head = 1, tail = 0 }
end

local function save_meta(meta)
    local ok, encoded = pcall(json.encode, meta)
    if ok and encoded then
        kv_set(KEY_META, encoded)
    end
end

function store.init()
    if fskv and fskv.init then
        local ok, res = pcall(fskv.init)
        if ok and res then
            kv_ready = true
            log.info("store", "fskv init ok")
        else
            log.warn("store", "fskv init failed, fallback to memory", res)
        end
    else
        log.warn("store", "fskv module unavailable, fallback to memory")
    end

    mem_stats.rx = tonumber(kv_get("stat_rx", 0)) or 0
    mem_stats.tx = tonumber(kv_get("stat_tx", 0)) or 0
    mem_stats.fail = tonumber(kv_get("stat_fail", 0)) or 0
    mem_stats.last_hb_day = tostring(kv_get("last_hb_day", "") or "")
end

-- 配置读取（fskv 覆盖优先，未设置则回落 config.lua）
function store.get_webhook()
    local v = kv_get("cfg_webhook", nil)
    if type(v) == "string" and #v > 0 then
        return v
    end
    return config.feishu_webhook
end

function store.set_webhook(url)
    return kv_set("cfg_webhook", tostring(url or ""))
end

function store.get_secret()
    local v = kv_get("cfg_secret", nil)
    if type(v) == "string" then
        return v
    end
    return config.feishu_secret
end

function store.set_secret(secret)
    return kv_set("cfg_secret", tostring(secret or ""))
end

function store.get_alias()
    local v = kv_get("cfg_alias", nil)
    if type(v) == "string" and #v > 0 then
        return v
    end
    return config.device_alias
end

function store.set_alias(alias)
    return kv_set("cfg_alias", tostring(alias or ""))
end

function store.get_heartbeat_time()
    local h = tonumber(kv_get("cfg_hb_hour", config.heartbeat_hour)) or config.heartbeat_hour
    local m = tonumber(kv_get("cfg_hb_min", config.heartbeat_minute)) or config.heartbeat_minute
    return h, m
end

-- 统计信息
function store.inc_rx()
    mem_stats.rx = mem_stats.rx + 1
    kv_set("stat_rx", mem_stats.rx)
end

function store.inc_tx()
    mem_stats.tx = mem_stats.tx + 1
    kv_set("stat_tx", mem_stats.tx)
end

function store.inc_fail()
    mem_stats.fail = mem_stats.fail + 1
    kv_set("stat_fail", mem_stats.fail)
end

function store.get_stats()
    return {
        rx = mem_stats.rx,
        tx = mem_stats.tx,
        fail = mem_stats.fail,
        pending = store.queue_len(),
        kv_ready = kv_ready,
    }
end

function store.get_last_heartbeat_day()
    return mem_stats.last_hb_day
end

function store.set_last_heartbeat_day(day_str)
    mem_stats.last_hb_day = tostring(day_str or "")
    kv_set("last_hb_day", mem_stats.last_hb_day)
end

-- 短信持久化队列（FIFO）
function store.queue_len()
    if not kv_ready then
        return #mem_queue
    end
    local meta = load_meta()
    if meta.tail < meta.head then
        return 0
    end
    return meta.tail - meta.head + 1
end

function store.enqueue_sms(item)
    if not kv_ready then
        if #mem_queue >= config.max_queue_size then
            table.remove(mem_queue, 1)
            log.warn("store", "mem queue full, dropped oldest sms")
        end
        table.insert(mem_queue, item)
        return #mem_queue
    end

    local meta = load_meta()
    local count = (meta.tail >= meta.head) and (meta.tail - meta.head + 1) or 0
    while count >= config.max_queue_size do
        kv_del(KEY_PREFIX .. tostring(meta.head))
        meta.head = meta.head + 1
        count = count - 1
        log.warn("store", "fskv queue full, dropped oldest sms")
    end

    meta.tail = meta.tail + 1
    local ok, encoded = pcall(json.encode, item)
    if not ok or not encoded then
        log.error("store", "json encode sms item failed")
        return count
    end
    kv_set(KEY_PREFIX .. tostring(meta.tail), encoded)
    save_meta(meta)
    return meta.tail - meta.head + 1
end

function store.peek_sms()
    if not kv_ready then
        return mem_queue[1]
    end
    local meta = load_meta()
    while meta.head <= meta.tail do
        local raw = kv_get(KEY_PREFIX .. tostring(meta.head), nil)
        if type(raw) == "string" and #raw > 0 then
            local ok, item = pcall(json.decode, raw)
            if ok and type(item) == "table" then
                return item, meta.head
            end
        end
        -- 跳过损坏或丢失的槽位
        kv_del(KEY_PREFIX .. tostring(meta.head))
        meta.head = meta.head + 1
        save_meta(meta)
    end
    return nil
end

function store.pop_sms()
    if not kv_ready then
        return table.remove(mem_queue, 1)
    end
    local meta = load_meta()
    if meta.head > meta.tail then
        return nil
    end
    kv_del(KEY_PREFIX .. tostring(meta.head))
    meta.head = meta.head + 1
    if meta.head > meta.tail then
        meta.head = 1
        meta.tail = 0
    end
    save_meta(meta)
    return true
end

function store.clear_queue()
    if not kv_ready then
        mem_queue = {}
        return
    end
    local meta = load_meta()
    for i = meta.head, meta.tail do
        kv_del(KEY_PREFIX .. tostring(i))
    end
    save_meta({ head = 1, tail = 0 })
end

return store
