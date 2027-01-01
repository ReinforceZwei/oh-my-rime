--[[
简拼单独记词频。

脚本翻译器的用户词库只按完整拼音记（shi / shuo）。s、sh 是拼写运算推出来的别名，
共用那一个权重，所以「说」一旦在全拼里压过「是」，打 s 也会把「说」排到前面。

这里在提交时看本次实际敲下的编码：
- 能切成完整音节（shi、shuo、woshi）的，不记，仍交给原来的用户词库
- 切不开的（s、sh、ss）按「编码 + 词」单独累加
下次同一个编码，把次数最高（同次取最近一次）的词插到最前。
选别的词会继续累加，次数反超后首选跟着变。

重置：删掉用户目录里的 abbrev_learner.userdb 再重新部署。
]]

local M = {}

-- 从 rime_mint 词库抽出的无声调音节，另加方案接受的 v 全拼（jv=ju 等）。
-- 单字母 a/e/o/n 与 ng 是「啊/额/哦/嗯」的全拼，不当简拼记。
local SYLLABLE_LIST = [[
a e n o ai an ao ba bi bo bu ca ce ci cu da de di du ei en er fa fo fu ga ge
gu ha he hu ji ju jv ka ke ku la le li lo lu lv ma me mi mo mu na ne ng ni
nu nv ou pa pi po pu qi qu qv re ri ru sa se si su ta te ti tu wa wo wu xi
xu xv ya ye yi yo yu yv za ze zi zu ang bai ban bao bei ben bie bin cai can
cao cei cen cha che chi chu cou cui cun cuo dai dan dao dei den dia die diu
dou dui dun duo eng fan fei fen fou gai gan gao gei gen gou gua gui gun guo
hai han hao hei hen hou hua hui hun huo jia jie jin jiu jue jun kai kan kao
kei ken kou kua kui kun kuo lai lan lao lei lia lie lin liu lou lun luo lve
mai man mao mei men mie min miu mou nai nan nao nei nen nie nin niu nou nun
nuo nve pai pan pao pei pen pie pin pou qia qie qin qiu que qun ran rao ren
rou rua rui run ruo sai san sao sen sha she shi shu sou sui sun suo tai tan
tao tei tie tou tui tun tuo wai wan wei wen xia xie xin xiu xue xun yan yao
yin you yue yun zai zan zao zei zen zha zhe zhi zhu zou zui zun zuo bang
beng bian biao bing cang ceng chai chan chao chen chou chua chui chun chuo
cong cuan dang deng dian diao ding dong duan fang feng fiao gang geng gong
guai guan hang heng hong huai huan jian jiao jing juan kang keng kong kuai
kuan lang leng lian liao ling long luan mang meng mian miao ming nang neng
nian niao ning nong nuan pang peng pian piao ping qian qiao qing quan rang
reng rong ruan sang seng shai shan shao shei shen shou shua shui shun shuo
song suan tang teng tian tiao ting tong tuan wang weng xian xiao xing xuan
yang ying yong yuan zang zeng zhai zhan zhao zhei zhen zhou zhua zhui zhun
zhuo zong zuan biang chang cheng chong chuai chuan guang huang jiang jiong
kuang liang niang qiang qiong shang sheng shuai shuan xiang xiong zhang
zheng zhong zhuai zhuan chuang shuang zhuang
]]

local SYLLABLES = {}
local MAX_SYL = 1
for syl in SYLLABLE_LIST:gmatch("%S+") do
    SYLLABLES[syl] = true
    if #syl > MAX_SYL then
        MAX_SYL = #syl
    end
end

local TICK_KEY = "\0tick"
local DEFAULT_QUALITY = 1e9
local MAX_CODE = 32
local MAX_TEXT = 96

function M.is_full_pinyin(code)
    if code == "" then
        return false
    end
    local n = #code
    local ok = { [0] = true }
    for i = 0, n - 1 do
        if ok[i] then
            local last = i + MAX_SYL
            if last > n then
                last = n
            end
            for j = i + 1, last do
                if SYLLABLES[code:sub(i + 1, j)] then
                    ok[j] = true
                end
            end
        end
    end
    return ok[n] == true
end

-- 只留小写字母。空格和 ` 是音节分隔，不参与「是不是全拼」的判断，也不写入键。
function M.normalize(code)
    if type(code) ~= "string" then
        return ""
    end
    return (code:lower():gsub("[ `]", ""))
end

function M.should_learn(code, text)
    if type(code) ~= "string" or not code:match("^[a-z]+$") then
        return false
    end
    if #code > MAX_CODE then
        return false
    end
    if type(text) ~= "string" or text == "" or #text > MAX_TEXT then
        return false
    end
    -- 没有非 ASCII，多半是英文或原样上屏
    if not text:find("[\128-\255]") then
        return false
    end
    if M.is_full_pinyin(code) then
        return false
    end
    return true
end

function M.parse_value(v)
    if type(v) ~= "string" then
        return 0, 0
    end
    local n, t = v:match("^(%d+):(%d+)$")
    if not n then
        return 0, 0
    end
    return tonumber(n) or 0, tonumber(t) or 0
end

function M.next_tick(db)
    local n = tonumber(db:fetch(TICK_KEY)) or 0
    n = n + 1
    db:update(TICK_KEY, tostring(n))
    return n
end

function M.remember(db, code, text)
    local key = code .. "\t" .. text
    local count = M.parse_value(db:fetch(key))
    local tick = M.next_tick(db)
    db:update(key, string.format("%d:%d", count + 1, tick))
end

function M.lookup_best(db, code)
    local acc = db:query(code .. "\t")
    if not acc then
        return nil
    end
    local best_text, best_count, best_tick
    for k, v in acc:iter() do
        local kcode, ktext = k:match("^([^\t]*)\t(.*)$")
        if kcode == code and ktext ~= nil and ktext ~= "" then
            local count, tick = M.parse_value(v)
            if count > 0 and (not best_text
                or count > best_count
                or (count == best_count and tick > best_tick)) then
                best_text, best_count, best_tick = ktext, count, tick
            end
        end
    end
    return best_text
end

local function genuine_of(cand)
    local ok, g = pcall(function()
        return cand:get_genuine()
    end)
    if ok and g and g.text and g.text ~= "" then
        return g
    end
    return cand
end

local function learn_segment(env, input, seg)
    if not seg or not seg:has_tag("abc") then
        return
    end
    local cand = seg:get_selected_candidate()
    if not cand then
        return
    end
    local g = genuine_of(cand)
    local text = g.text or ""
    -- start/end 是整段输入里的字节下标，end 不含在内
    local code = M.normalize(input:sub((seg.start or 0) + 1, seg._end or 0))
    if not M.should_learn(code, text) then
        return
    end
    M.remember(env.db, code, text)
end

function M.on_commit(env, ctx)
    if not env.db then
        return
    end
    local comp = ctx.composition
    if not comp or comp:empty() then
        return
    end
    local input = ctx.input or ""
    -- 句号等标点会和前面的拼音一起提交，最后一段未必是 abc。
    -- 逐段记，s。才会记到 s，而不是被标点段挡住。
    local segm = comp:toSegmentation()
    if segm and segm.size and segm.size > 0 then
        input = segm.input or input
        for i = 0, segm.size - 1 do
            learn_segment(env, input, segm:get_at(i))
        end
        return
    end
    learn_segment(env, input, comp:back())
end

function M.init(env)
    -- LevelDb 只在 Rime 里存在；测试直接调用上面的纯函数。
    if type(LevelDb) ~= "function" then
        return
    end
    local ok, db = pcall(LevelDb, "abbrev_learner")
    if not ok or not db or not db:open() then
        return
    end
    env.db = db
    local config = env.engine.schema.config
    local ns = (env.name_space or ""):gsub("^%*", "")
    local path = ns .. "/initial_quality"
    local q = config:get_double(path)
    if q == nil then
        q = config:get_int(path)
    end
    if not q or q <= 0 then
        q = DEFAULT_QUALITY
    end
    env.quality = q
    env.conn = env.engine.context.commit_notifier:connect(function(ctx)
        pcall(M.on_commit, env, ctx)
    end)
end

function M.fini(env)
    if env.conn then
        env.conn:disconnect()
        env.conn = nil
    end
    if env.db then
        env.db:close()
        env.db = nil
    end
end

function M.func(input, seg, env)
    if not env.db then
        return
    end
    if not seg:has_tag("abc") then
        return
    end
    if type(input) ~= "string" or not input:match("^[a-z]+$") then
        return
    end
    if M.is_full_pinyin(input) then
        return
    end
    local text = M.lookup_best(env.db, input)
    if not text then
        return
    end
    local cand = Candidate("abbrev", seg.start, seg._end, text, "")
    cand.quality = env.quality or DEFAULT_QUALITY
    yield(cand)
end

return M
