-- 纯逻辑测试，不加载 Rime。在仓库根目录：lua lua/abbrev_learner_test.lua
package.path = "lua/?.lua;" .. package.path
local L = require("abbrev_learner")

local failed = 0
local function eq(name, got, expect)
    if got ~= expect then
        failed = failed + 1
        print("FAIL " .. name .. " got=" .. tostring(got) .. " expect=" .. tostring(expect))
    end
end

eq("s", L.is_full_pinyin("s"), false)
eq("sh", L.is_full_pinyin("sh"), false)
eq("shi", L.is_full_pinyin("shi"), true)
eq("shuo", L.is_full_pinyin("shuo"), true)
eq("a", L.is_full_pinyin("a"), true)
eq("n", L.is_full_pinyin("n"), true)
eq("ng", L.is_full_pinyin("ng"), true)
eq("ss", L.is_full_pinyin("ss"), false)
eq("bs", L.is_full_pinyin("bs"), false)
eq("woshi", L.is_full_pinyin("woshi"), true)
eq("shide", L.is_full_pinyin("shide"), true)
eq("piang", L.is_full_pinyin("piang"), true)
eq("xian", L.is_full_pinyin("xian"), true)
eq("jv", L.is_full_pinyin("jv"), true)
eq("zh", L.is_full_pinyin("zh"), false)
eq("shuang", L.is_full_pinyin("shuang"), true)
eq("empty", L.is_full_pinyin(""), false)

eq("norm", L.normalize("S h`"), "sh")
eq("learn s", L.should_learn("s", "是"), true)
eq("learn sh", L.should_learn("sh", "说"), true)
eq("skip shi", L.should_learn("shi", "是"), false)
eq("skip shuo", L.should_learn("shuo", "说"), false)
eq("skip a", L.should_learn("a", "啊"), false)
eq("learn ss", L.should_learn("ss", "搜索"), true)
eq("skip full phrase", L.should_learn("woshi", "我是"), false)
eq("skip ascii", L.should_learn("s", "so"), false)
eq("skip empty", L.should_learn("s", ""), false)

local function fake_db()
    local data = {}
    local db = {}
    function db:fetch(k)
        return data[k]
    end
    function db:update(k, v)
        data[k] = v
        return true
    end
    function db:query(prefix)
        local rows = {}
        for k, v in pairs(data) do
            if k:sub(1, #prefix) == prefix then
                rows[#rows + 1] = { k, v }
            end
        end
        table.sort(rows, function(a, b)
            return a[1] < b[1]
        end)
        return {
            iter = function()
                local i = 0
                return function()
                    i = i + 1
                    local row = rows[i]
                    if not row then
                        return nil
                    end
                    return row[1], row[2]
                end
            end,
        }
    end
    return db
end

local db = fake_db()
L.remember(db, "s", "说")
eq("first s", L.lookup_best(db, "s"), "说")
L.remember(db, "s", "是")
-- 次数相同，后选的排前面
eq("tie newest", L.lookup_best(db, "s"), "是")
L.remember(db, "s", "说")
L.remember(db, "s", "说")
eq("count wins", L.lookup_best(db, "s"), "说")
L.remember(db, "sh", "说")
eq("sh isolated", L.lookup_best(db, "sh"), "说")
eq("s unchanged", L.lookup_best(db, "s"), "说")
eq("shi untouched", L.lookup_best(db, "shi"), nil)
-- 前缀不能串到更长的编码
eq("no bleed", L.lookup_best(db, "s") == "sh", false)

if failed == 0 then
    print("ok")
else
    print(failed .. " failed")
    os.exit(1)
end
