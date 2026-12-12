-- 江湖录 SmallWorld
-- 行走江湖，恩怨分明：维护一份故人名录；点"在附近"页签或绑定按键后，
-- 依次对名录里的每个名字执行 /targetexact，命中即给出提示。
-- 平时手动选中的人如果恰好在名录里，也会提醒。
-- 寻访结束后名单切到"在附近"视图，只显示寻到的人，点一行即选中；
-- 这个视图是临时的，关窗即清。
--
-- 界面风格参考 Dialogue UI（Peterodox）的棕色羊皮纸主题（Book 风格）：
-- 面板底色采样自其 Theme_Brown 贴图，配深棕文字、皮革色按钮、砖红点缀。

local ADDON_NAME = "SmallWorld";
local MEDIA = "Interface/AddOns/SmallWorld/Media/";

-- 给按键绑定界面用的标题（Bindings.xml 引用这个全局字符串；切语言时由 ApplyLocale 更新）
SMALLWORLD_HEADER = "江湖录";

------------------------------------------------------------------------
-- 双语文案
-- T(中文, English)：按当前语言取词。语言来源 db.locale（设置页「语言」行可切），
-- 没设过就跟随客户端 GetLocale()。聊天行统一走 Msg(颜色, 中文, English, 格式参数...)，
-- 前缀是当前语言的产品名。
------------------------------------------------------------------------
local lang = "zh"; -- "zh" / "en"

local function T(zh, en)
	if lang == "en" then
		return en;
	end
	return zh;
end

local function AppTitle()
	return T("江湖录", "Small World");
end

local function EvalLang()
	-- 注意：这里不能引用文件后方的 local db（声明在后会读到全局 nil），直接看存档全局
	if SmallWorldDB and (SmallWorldDB.locale == "zh" or SmallWorldDB.locale == "en") then
		lang = SmallWorldDB.locale;
	else
		lang = ((GetLocale and GetLocale()) == "zhCN") and "zh" or "en";
	end
end

local function Msg(color, zh, en, ...)
	local body = T(zh, en);
	if select("#", ...) > 0 then
		body = body:format(...);
	end
	print(("|cff%s[%s]|r %s"):format(color, AppTitle(), body));
end

local function MsgDiag(zh, en, ...) -- 诊断行：灰色 [江湖录·诊断] 前缀
	local body = T(zh, en);
	if select("#", ...) > 0 then
		body = body:format(...);
	end
	print(("|cff7f7f7f[%s]|r %s"):format(T("江湖录·诊断", "Small World diag"), body));
end

EvalLang();
SMALLWORLD_HEADER = AppTitle();

-- Dialogue UI 棕色主题配色（底色采样自本地 Theme_Brown 贴图：205,165,117）
local BROWN       = {0.190, 0.170, 0.130}; -- 主文字（DUI DarkBrown）
local BROWN_DIM   = {0.420, 0.360, 0.280};
local BROWN_FAINT = {0.580, 0.510, 0.400};
local BRICK       = {0.416, 0.180, 0.165}; -- 点缀红（DUI Brick）
local LIGHTBROWN  = {0.500, 0.360, 0.240}; -- 分隔线（DUI LightBrown）
local IVORY       = {0.960, 0.930, 0.870}; -- 深色按钮上的文字（DUI Ivory）
local IVORY_SOFT  = {0.930, 0.890, 0.800}; -- 皮革按钮静置文字（保证和深底拉开对比）
local BTN_N       = {0.300, 0.230, 0.150}; -- 皮革色按钮
local BTN_H       = {0.430, 0.330, 0.220};
local SCAN_H      = {0.530, 0.250, 0.220}; -- 主按钮悬停
local INPUT_TINT  = {0.800, 0.720, 0.590}; -- 输入框（比面板略深的羊皮纸色）
local RED         = {1.000, 0.125, 0.125}; -- 命中横幅描边（DUI WarningRed）

local SLICE = 32;       -- 白色圆角贴图的 9 宫格边距
local PSLICE = 48;      -- 羊皮纸贴图的 9 宫格边距

-- SmallWorldDB 是插件存盘的唯一数据（SavedVariables，退出或 /reload 时由客户端写进 WTF 目录）：
--   names        = { "名 姓", ... }                名单，按录入顺序
--   fontSize     = 12                               名单字号，界面上的 - / + 调节
--   ui           = { point, relPoint, x, y, w, h }  窗口位置和尺寸，拖动缩放后自动记忆
--   minimapAngle = 弧度                              小地图按钮位置，拖动后自动记忆
local db;
local baseFontSize = 12; -- 客户端 GameFontHighlight 的字号，读档时取一次；默认字号和行高都以此为基准
local lookup = {}; -- [大写名字] = true，大小写不敏感的查找表
local diag = { added = 0, nonplayer = 0, secret = 0, empty = 0 }; -- 诊断计数：只在内存、不存盘，/sw debug 打印
local rows = {};   -- 当前的名单行 UI

local frame; -- 主窗口（CreateUI 里创建）

------------------------------------------------------------------------
-- 小工具
------------------------------------------------------------------------

-- 创建一张 9 宫格白色圆角贴图并调色（color 为 {r,g,b} 色表）
-- 注意：不要写成 f(unpack(t), x) —— unpack 在参数列表中间会被截断成一个值
local function Rounded(parent, layer, color, alpha, slice)
	local tex = parent:CreateTexture(nil, layer);
	tex:SetTexture(MEDIA .. "Rounded.png");
	tex:SetTextureSliceMargins(slice or SLICE, slice or SLICE, slice or SLICE, slice or SLICE);
	tex:SetVertexColor(color[1], color[2], color[3], alpha or 1);
	return tex;
end

-- 圆角描边环（白色环，运行时调色，叠在圆角底板上边角对齐）
local function RoundedBorder(parent, layer, color, alpha, slice)
	local tex = parent:CreateTexture(nil, layer);
	tex:SetTexture(MEDIA .. "RoundedBorder.png");
	tex:SetTextureSliceMargins(slice or SLICE, slice or SLICE, slice or SLICE, slice or SLICE);
	tex:SetVertexColor(color[1], color[2], color[3], alpha or 1);
	return tex;
end

-- 直接使用自带颜色的成品贴图（羊皮纸面板/描边/圆环，不做顶点调色）
local function Textured(parent, layer, file, slice)
	local tex = parent:CreateTexture(nil, layer);
	tex:SetTexture(MEDIA .. file);
	if slice then
		tex:SetTextureSliceMargins(slice, slice, slice, slice);
	end
	return tex;
end

-- 默认字号取客户端 GameFontHighlight 的字号：没调过字号时，界面和没有这个设置时一模一样
local function BaseFontSize()
	local _, size = GameFontHighlight:GetFont();
	if type(size) == "number" and size > 0 then
		return size;
	end
	return 12;
end

------------------------------------------------------------------------
-- 名字处理
------------------------------------------------------------------------

-- 清理输入：只去首尾空白（含全角空格），中间内容原样保留。
-- 无限服取名规则和传统魔兽不同（名字更长、可含空格），插件不做取名规则校验，
-- 只限制超长防误粘（64 字符 ≈ 20 个汉字）。
local function NormName(text)
	if not text then
		return nil;
	end
	text = text:gsub("^[　%s]+", ""):gsub("[　%s]+$", "");
	if text == "" then
		return nil;
	end
	if #text > 64 then
		return nil, "long";
	end
	return text;
end

local function RebuildLookup()
	wipe(lookup);
	for _, name in ipairs(db.names) do
		lookup[strupper(name)] = true;
	end
end

local function IsOnList(name)
	return lookup[strupper(name)] == true;
end

-- 备注标签注册表：分组/名字/颜色都在这里，加标签或改样式只动这张表
-- label/labelEn 双语：界面文字走 T(label, labelEn)；key 是存盘令牌，永不翻译
local NOTE_TAGS = {
	{ group = "时空组", groupEn = "Time & Place", items = {
		{ key = "pos",  label = "当前位置", labelEn = "Location", hex = "7fc8ff" },
		{ key = "time", label = "时间", labelEn = "Time", hex = "7fc8ff", custom = true },
	} },
	{ group = "行为组", groupEn = "Deeds", items = {
		{ key = "bully", label = "欺负小号", labelEn = "Lowbie bully", hex = "ff6a6a" },
		{ key = "sneak", label = "搞偷袭",   labelEn = "Ganker",      hex = "ffa040" },
	} },
};

-- 插入时的快照值：位置取小地图区域名，时间取年月日时分；静态标签取当前语言的标签名
local function NoteSnapshot(item)
	if item.key == "pos" then
		return (GetMinimapZoneText and GetMinimapZoneText()) or "";
	end
	if item.key == "time" then
		return (date and date("%Y-%m-%d %H:%M")) or "";
	end
	return T(item.label, item.labelEn);
end

-- 渲染备注原文：{标签:快照} -> 按注册表上色的文字（样式改动只动 NOTE_TAGS）
local function RenderNoteText(raw)
	if not raw or raw == "" then
		return nil;
	end
	local out = raw:gsub("%{([%w]+):([^}]*)%}", function(key, value)
		for _, g in ipairs(NOTE_TAGS) do
			for _, it in ipairs(g.items) do
				if it.key == key then
					return ("|cff%s%s|r"):format(it.hex, value);
				end
			end
		end
		return value;
	end);
	return out;
end



function SmallWorld_NoteRenderName(name)
	if not db.notes then
		return nil;
	end
	return RenderNoteText(db.notes[name]);
end

-- 编辑框显示 <-> 令牌：框内是友好的 [标签：快照] 形式，存盘换回 {key:快照}
local function NoteItemByKey(key)
	for _, g in ipairs(NOTE_TAGS) do
		for _, it in ipairs(g.items) do
			if it.key == key then
				return it;
			end
		end
	end
	return nil;
end

local function NoteItemByLabel(label)
	for _, g in ipairs(NOTE_TAGS) do
		for _, it in ipairs(g.items) do
			if it.label == label or it.labelEn == label then
				return it;
			end
		end
	end
	return nil;
end

local function NoteTokenToDisplay(raw)
	if not raw or raw == "" then
		return "";
	end
	return (raw:gsub("%{([^:}]+):([^}]*)%}", function(key, snap)
		local it = NoteItemByKey(key);
		if not it then
			return "{" .. key .. ":" .. snap .. "}"; -- 未知键保留原文
		end
		if it.key == "pos" or it.key == "time" or snap == "" or snap == it.label or snap == it.labelEn then
			return "【" .. snap .. "】";
		end
		return "【" .. T(it.label, it.labelEn) .. T("：", ": ") .. snap .. "】";
	end));
end

local function NoteDisplayToToken(disp)
	if not disp or disp == "" then
		return "";
	end
	return (disp:gsub("【([^】]*)】", function(content)
		-- 中文全角冒号和英文冒号+空格都认（备注可能是在另一种语言下写的）
		local label, snap = content:match("^(.-)：(.-)$");
		if not label then
			label, snap = content:match("^(.-): (.+)$");
		end
		local it = label and NoteItemByLabel(label);
		if it then
			return "{" .. it.key .. ":" .. (snap or T(it.label, it.labelEn)) .. "}";
		end
		if content:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d$") then
			return "{time:" .. content .. "}";
		end
		return "{pos:" .. content .. "}"; -- 其余按当前位置理解（时空样式）
	end));
end

-- 秘密值检测：这台客户端把部分单位的名字做成"秘密值"（如副本里的怪），插件代码
-- 一旦比较或运算它就立即报错，只能先用 issecretvalue 判断。
-- issecretvalue 不存在（非 Forever 客户端）= 没有秘密值；调用出错按"读不到"处理——宁可不认，不可报错
local function IsUnreadable(value)
	if type(issecretvalue) ~= "function" then
		return false;
	end
	local ok, isSecret = pcall(issecretvalue, value);
	if not ok then
		return true;
	end
	return isSecret and true or false;
end

-- 全文件唯一读单位名字的入口，两条规矩顺序不能换：
--   1. 不是玩家不读（UnitIsPlayer 不受秘密值影响）——副本里怪的名字是秘密值，读了也没法用；
--   2. UnitName 的两个返回值先过秘密值检测，再交给调用方做任何比较。
-- 返回：可读的名、姓（或服务器名）；读不到时前两个都是 nil。why = 读不到的原因
-- （nonplayer / secret / empty），只给诊断用
local function ReadPlayerName(unit)
	if not (unit and UnitIsPlayer and UnitIsPlayer(unit)) then
		diag.nonplayer = diag.nonplayer + 1;
		return nil, nil, "nonplayer";
	end
	local first, second = UnitName(unit);
	if IsUnreadable(first) or IsUnreadable(second) then
		diag.secret = diag.secret + 1;
		return nil, nil, "secret";
	end
	if not first or first == "" then
		diag.empty = diag.empty + 1;
		return nil, nil, "empty";
	end
	return first, second, nil;
end

-- 拼全名：无限服对别的玩家返回"名, 姓"两个值，自己的角色全名合在第一个值里。
-- 第二位有时是服务器名而不是姓（social_diary 同款防御），是服务器名就不拼
local function JoinName(first, second)
	if not (second and second ~= "") then
		return first;
	end
	local realm = GetRealmName and GetRealmName();
	if realm and second ~= realm then
		return first .. " " .. second;
	end
	return first;
end

-- 单位的全名；不是玩家、或名字读不到（秘密值）时返回 nil
local function JoinUnitName(unit)
	local first, second = ReadPlayerName(unit);
	if not first then
		return nil;
	end
	return JoinName(first, second);
end

local function GetTargetName()
	return JoinUnitName("target");
end

-- 外部递来的名字（如右键菜单的 contextData.name）：不是秘密值、是非空字符串才可用
local function ReadableName(value)
	if IsUnreadable(value) then
		return nil;
	end
	if type(value) ~= "string" or value == "" then
		return nil;
	end
	return value;
end

-- 名字匹配：三层兜底（ForeverGuide 稀有怪检测同款形状防御）。返回名录里的全名或 nil。
-- 入参只允许来自 ReadPlayerName（已过秘密值检测），所以这里可以直接比较
local function MatchListedName(first, second)
	if not first or first == "" then
		return nil;
	end
	local realm = GetRealmName and GetRealmName();
	if second and second ~= "" and not (realm and second == realm) then
		local full = first .. " " .. second;
		return IsOnList(full) and full or nil;
	end
	if IsOnList(first) then
		return first;
	end
	-- 只给得出"名"：名单里名相同且唯一者即认，同名歧义宁可漏报不误报
	local match = nil;
	for _, full in ipairs(db.names) do
		local listFirst = full:match("^(%S+)%s") or full;
		if strupper(listFirst) == strupper(first) then
			if match and match ~= full then
				return nil;
			end
			match = full;
		end
	end
	return match;
end

-- UTF-8 工具：字符计数 / 按字符数定位字节
local function NoteCharCount(text)
	local n, i = 0, 1;
	while i <= #text do
		local b = string.byte(text, i);
		if b >= 0xF0 then i = i + 4; elseif b >= 0xE0 then i = i + 3; elseif b >= 0xC0 then i = i + 2; else i = i + 1; end
		n = n + 1;
	end
	return n;
end







-- 读姓名板：不用点击就能枚举周围所有单位。返回名录中人的全名列表和姓名板总数。
-- 姓名板帧上常取不到单位令牌（实测 2026-12-05），按标准命名补一个：nameplate1……
local function NamesFromNameplates()
	local found = {};
	local total = 0;
	if not (C_NamePlate and C_NamePlate.GetNamePlates) then
		return found, total;
	end
	for i, plate in ipairs(C_NamePlate.GetNamePlates()) do
		-- 只认帧上盖了令牌的姓名板。这台客户端经常不给令牌，而按序号拼的
		-- "nameplateN" 指向的单位是错的（实测 5 块板全读成同一个怪名）——宁缺毋错
		local unit = plate.namePlateUnitToken;
		if type(unit) == "string" and unit ~= "" then
			total = total + 1;
			local first, second = ReadPlayerName(unit); -- 只读玩家：怪的名字是秘密值，不碰
			local name = MatchListedName(first, second);
			if name then
				found[strupper(name)] = name;
			end
		end
	end
	local list = {};
	for _, name in pairs(found) do
		list[#list + 1] = name;
	end
	return list, total;
end

-- 对账：以"事件令牌是否仍存活"为准清理"在附近"。不能用姓名板序号拼令牌做基准——
-- 实测这台客户端帧上不给令牌时，按序号拼出来的令牌指向的单位是错的（张冠李戴），
-- 会把刚进场的真重逢 2 秒内清掉。每个入列者都有 ADDED 递上来的令牌，查它还活着没
local ReconcileNearby = function()
	if not frame or not frame.nearby or next(frame.nearby) == nil then
		return;
	end
	local alive = {};
	if frame.plateNames then
		for token, n in pairs(frame.plateNames) do
			if UnitExists(token) then
				alive[strupper(n)] = true;
			end
		end
	end
	if removed then
		SmallWorld_UpdatePill();
		SmallWorld_RefreshSubTabs();
		if frame:IsShown() and frame.filter == "found" then
			SmallWorld_ApplyFilter();
		end
	end
end

------------------------------------------------------------------------
-- 数据操作
------------------------------------------------------------------------

-- 自定义标签：用户在设置页创建，存 db.customTags；故人绑定的标签存 db.nameTags
-- 格式：customTags = { { name = "标签名", hex = "ff6a6a" }, ... }
--       nameTags   = { ["故人名"] = "标签名" }

local function GetCustomTags()
	return db.customTags or {};
end

-- 渲染一个标签文字（带注册表颜色），找不到就用暗棕
local function TagColoredText(tagName, text)
	for _, ct in ipairs(GetCustomTags()) do
		if ct.name == tagName then
			return "|cff" .. ct.hex .. (text or tagName) .. "|r";
		end
	end
	return text or tagName;
end

-- 标签列表（用于渲染和下拉框）
local function GetTagList()
	local tags = {};
	for _, ct in ipairs(db.customTags or {}) do
		tags[#tags + 1] = ct;
	end
	return tags;
end

function SmallWorld_AddName(text)
	if not db then
		return;
	end
	local name, reason = NormName(text);
	if not name then
		if reason == "long" then
			Msg("ff2020", "名字过长（上限 64 字符，约 20 个汉字）。", "Name too long (64 characters max).");
		else
			Msg("ffd100", "请先点上方输入框输入名字，再点录入（或直接回车）。", "Type a name in the box above, then click Add (or press Enter).");
		end
		return;
	end
	if IsOnList(name) then
		Msg("7f7f7f", "%s 已在名录中。", "%s is already on the list.", name);
		return;
	end
	db.names[#db.names + 1] = name;
	RebuildLookup();
	-- 录入瞬间补扫：人在 40 码内时其姓名板早已出现，不会再有 ADDED 事件，主动补一次在场判定
	if frame then
		-- 先核对令牌表（事件递过令牌但帧上没盖章时也有效）
		if frame.plateNames then
			for token, n in pairs(frame.plateNames) do
				if strupper(n) == strupper(name) and UnitExists(token) then
					SmallWorld_NoteNearby(name, token);
					break;
				end
			end
		end
		-- 再扫一遍帧上盖章的姓名板，把其他在场的名单内的人也一并补齐
		if C_NamePlate and C_NamePlate.GetNamePlates then
			for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
				local unit = plate.namePlateUnitToken;
				if type(unit) == "string" and unit ~= "" then
					local matched = MatchListedName(ReadPlayerName(unit));
					if matched then
						SmallWorld_NoteNearby(matched, unit);
					end
				end
			end
		end
	end
	if frame and frame.filter == "found" and not frame.nearby[strupper(name)] then
		frame.filter = "all"; -- 刚录入的人多半不在附近，切到"全部"让他可见
	end
	SmallWorld_RefreshRows();
	RefreshScanSecure();
	Msg("7fff7f", "已录入：%s", "Added: %s", name);
end

function SmallWorld_Remove(name)
	if not db then
		return;
	end
	for i, n in ipairs(db.names) do
		if strupper(n) == strupper(name) then
			tremove(db.names, i);
			break;
		end
	end
	RebuildLookup();
	if db.notes then
		db.notes[name] = nil;
	end
	SmallWorld_RefreshRows();
	RefreshScanSecure();
	Msg("7f7f7f", "已除名：%s", "Removed: %s", name);
end

function SmallWorld_AddCurrentTarget()
	-- 只支持玩家：目标是 NPC 时拒绝录入。先判类型再读名字——怪的名字可能是秘密值，不读
	if UnitExists("target") and UnitIsPlayer and not UnitIsPlayer("target") then
		Msg("ffd100", "只记录玩家，NPC 不再支持。", "Players only - NPCs are no longer tracked.");
		return;
	end
	local name = GetTargetName();
	if not name then
		Msg("ff2020", "没有选中目标，或目标名字不可读。", "No target selected, or its name is unreadable.");
		return;
	end
	SmallWorld_AddName(name);
end

------------------------------------------------------------------------
-- 扫描：安全按钮方案。
-- 新客户端禁止插件代码直接执行 /targetexact（RunMacroText 属于暴雪 UI 专属，
-- 直接调用会触发"已禁用"弹窗），只有玩家亲手点击安全按钮时，客户端才会
-- 替它执行一段宏。一条宏最多 255 字节，名录长了装不下，所以：
--   1) 名录按长度切成若干批，每批的宏正文放在一个隐藏的安全按钮里；
--   2) "在附近"页签和隐藏的扫描入口都是 SecureActionButton，宏只写一串 /click，
--      依次去点这些隐藏按钮（/click 是客户端内置的安全宏命令，被点的按钮
--      照常执行自己的宏）——玩家点一次，全部批次按顺序跑完；
--   3) 批数多到一条 /click 串都写不下时，往上再叠一层，做法相同。
-- 分批纯属内部细节，界面上不出现；隐藏扫描入口（/sw bind 的按键绑定）点的也是这套按钮。
-- /targetexact 只有成功时才会把目标切成该名字；命中提示由 PLAYER_TARGET_CHANGED 统一发。
------------------------------------------------------------------------

local MACRO_CHUNK_MAX = 230; -- 宏正文上限 255 字节，留余量
local CLICKER_PREFIX = "SmallWorldT"; -- 隐藏按钮的全局名前缀（/click 按名字引用）
local TEST_BUTTON = "SmallWorldTest"; -- /sw test 用的诊断按钮

local clickButtons = {}; -- [全局名] = 隐藏的安全按钮，按需创建后复用

-- 把名录按宏长度切成若干批；每个名字一行 /targetexact
local function BuildChunks()
	local chunks = {};
	local cur, curLen = {}, 0;
	for _, name in ipairs(db.names) do
		local line = "/targetexact " .. name;
		local addLen = #line + 1;
		if curLen + addLen > MACRO_CHUNK_MAX and #cur > 0 then
			chunks[#chunks + 1] = table.concat(cur, "\n");
			cur = {};
			curLen = 0;
		end
		cur[#cur + 1] = line;
		curLen = curLen + addLen;
	end
	if #cur > 0 then
		chunks[#chunks + 1] = table.concat(cur, "\n");
	end
	return chunks;
end

-- 把各批串成一棵 /click 树：叶子 = 各批宏正文，上一层节点的宏 = 一串 /click
-- 指向下一层。只有一批时根节点就是这批本身（扫描按钮直接执行它的宏）；
-- 多批时根节点是一串 /click，多到一条写不下就再叠一层。
-- 返回根节点和全部节点；节点 = { name, text }，name 同时是对应隐藏按钮的全局名。
local function BuildClickTree(chunks)
	local nodes = {};
	local function NewNode(text)
		local node = { name = CLICKER_PREFIX .. (#nodes + 1), text = text };
		nodes[#nodes + 1] = node;
		return node;
	end
	local level = {};
	for _, body in ipairs(chunks) do
		level[#level + 1] = NewNode(body);
	end
	-- 只有一批：扫描按钮直接执行这批的宏，不绕 /click
	if #level == 1 then
		return level[1], nodes;
	end
	while #level > 0 do
		local parents, lines, len = {}, {}, 0;
		for _, node in ipairs(level) do
			local line = "/click " .. node.name;
			if len + #line + 1 > MACRO_CHUNK_MAX and #lines > 0 then
				parents[#parents + 1] = NewNode(table.concat(lines, "\n"));
				lines, len = {}, 0;
			end
			lines[#lines + 1] = line;
			len = len + #line + 1;
		end
		parents[#parents + 1] = NewNode(table.concat(lines, "\n"));
		if #parents == 1 then
			return parents[1], nodes;
		end
		level = parents;
	end
	return nil, nodes;
end

-- 记一笔命中（按大写名去重）
local function AddHit(name)
	for _, hit in ipairs(frame.batchHits) do
		if strupper(hit) == strupper(name) then
			return;
		end
	end
	frame.batchHits[#frame.batchHits + 1] = name;
end

-- 采一笔：当前目标在名录里就记下（事件不触发，靠采样兜底）
local function SampleHit()
	if not frame.batchActive then
		return;
	end
	local name = GetTargetName();
	if name and IsOnList(name) then
		AddHit(name);
	end
end

-- 命中横幅：号角声 + 贴在目标头像框旁的红字（FinishScan 和事件路径共用）
-- noHorn = 只弹横幅不响号角（第一个故人之后的后续出现用）
-- 重逢音效候选：从客户端 SOUNDKIT 表按提示类关键字动态筛（表随客户端增删音效，这里不用改）
local SOUND_KEYWORDS = { "WARNING", "ALERT", "ALARM", "HEROIC_ENCOUNTER", "SCARY", "RARE" };
local function CollectAlertSounds()
	local found = {};
	if type(SOUNDKIT) == "table" then
		for key in pairs(SOUNDKIT) do
			if type(key) == "string" then
				for _, w in ipairs(SOUND_KEYWORDS) do
					if key:find(w) then
						found[#found + 1] = key;
						break;
					end
				end
			end
		end
	end
	table.sort(found);
	-- 默认号角固定第一位；按名字序补足，总数控制在 20 条上下
	local list = { "RAID_WARNING" };
	for _, key in ipairs(found) do
		if key ~= "RAID_WARNING" then
			list[#list + 1] = key;
			if #list >= 20 then
				break;
			end
		end
	end
	return list;
end

-- 播放重逢音效：用设置里选中的键名从 SOUNDKIT 取 ID；选了"无"就静默；未选/取不到回落默认号角
local function PlayAlertSound()
	local key = db.soundKey;
	if key == "NONE" then
		return;
	end
	local id = (key and SOUNDKIT and SOUNDKIT[key]) or (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959;
	PlaySound(id, "Master");
end

-- 寻访收尾：命中事件在点击处理结束后的同一帧派发，所以要等点击全部结束
-- 再过 0.35 秒，才关收集窗口、切换视图、报结果
local function FinishScan()
	frame.scanTimer = nil;
	if frame.scanChunksTestMode then
		frame.batchActive = false;
		Msg("ffd100", "测试点击已结束：角色喊出“江湖录通道测试”= /click 串接通道可用（这句就是嵌套宏的第一行）；没喊 = /click 被客户端拦截，告诉我换方案。", "Test click finished. If your character yelled the test line, /click chaining works; if not, /click is blocked on this client.");
		return;
	end
	SampleHit(); -- 收尾再采一笔：目标停在谁身上，谁就算找到
	local plateHits = NamesFromNameplates();
	for _, name in ipairs(plateHits) do
		SmallWorld_NoteNearby(name); -- 并入实时集合：姓名板看到 = 在附近（新面孔按策略弹横幅）
	end
	frame.batchActive = false;
	local hits = frame.batchHits or {};
	for _, name in ipairs(hits) do
		SmallWorld_NoteNearby(name); -- 寻访命中 = 刚刚点中过目标，必然在附近（本客户端宏切换目标不触发目标事件，必须显式入列）
	end
	if #hits > 0 then
		frame.filter = "found"; -- 有命中：切到"在附近"实时视图
		SmallWorld_RefreshSubTabs(); -- 视图变了，子页签按实时集合重算
		Msg("ff2020", "寻访完成，在附近 %d 人：%s", "Sweep done — %d nearby: %s", #hits, table.concat(hits, T("、", ", ")));
	end
	-- 0 命中不打印：胶囊计数和"在附近"列表本身就是结果
	if frame:IsShown() then
		SmallWorld_ApplyFilter();
	end
end

-- 开一个新的命中收集窗口：收集期间定时采样，多批执行有间隙时能多抓几个人
local function OpenBatch()
	frame.batchHits = {};
	frame.batchActive = true;
	for i = 1, 4 do
		C_Timer.After(0.08 * i, SampleHit);
	end
end

-- 每次点击结束都重排收尾定时器：一条 /click 链上最后一个按钮点完才结算
local function ScheduleFinish()
	if frame.scanTimer then
		frame.scanTimer:Cancel();
	end
	frame.scanTimer = C_Timer.NewTimer(0.35, FinishScan);
end

-- 取（或建）一个隐藏的安全按钮；挂在常驻面板上，关窗后宏「江湖录」照样能用。
-- 无论被窗口里的扫描按钮 /click 到，还是被动作条上的宏 /click 到，走同一套收尾
local function EnsureClickButton(name)
	local btn = clickButtons[name];
	if not btn then
		btn = CreateFrame("Button", name, frame.clickHolder, "SecureActionButtonTemplate");
		btn:SetSize(1, 1);
		btn:SetAttribute("type", "macro");
		btn:SetAttribute("macrotext", "");
		btn:RegisterForClicks("AnyDown", "AnyUp"); -- 按下/抬起都注册：兼容“按下施法”开或关，只会触发一次
		btn:SetScript("PreClick", function()
			if not frame.batchActive then
				OpenBatch();
			end
		end);
		btn:SetScript("PostClick", ScheduleFinish);
		clickButtons[name] = btn;
	end
	return btn;
end

-- 重建扫描按钮的宏文本与隐藏的分批按钮；战斗中改名录则推迟到脱战
function RefreshScanSecure()
	if not frame or not frame.scanBtn then
		return;
	end
	if InCombatLockdown() then
		frame.scanDirty = true;
		return;
	end
	frame.scanDirty = false;
	frame.scanChunksTestMode = false;
	local chunks = BuildChunks();
	frame.scanChunks = chunks;
	local root, nodes = BuildClickTree(chunks);
	for name, btn in pairs(clickButtons) do
		if name ~= TEST_BUTTON then
			btn:SetAttribute("macrotext", "");
		end
	end
	for _, node in ipairs(nodes) do
		EnsureClickButton(node.name):SetAttribute("macrotext", node.text);
	end
	frame.scanBtn:SetAttribute("macrotext", root and root.text or "");
	if frame.tabFound then
		frame.tabFound:SetAttribute("macrotext", root and root.text or "");
	end
end

-- 兼容旧入口（按键绑定/命令）：给出指引
function SmallWorld_Scan()
	Msg("ffd100", "寻访请点窗口里的「在附近」页签；或 /sw bind 键名 绑定快捷键。", "Click the Nearby tab to sweep; or /sw bind <key>.");
	SmallWorld_Toggle();
end

------------------------------------------------------------------------
-- 相逢：提示策略 = 0→1 音效+聊天行；宽横幅提示已按需求移除（胶囊+音效足够）
------------------------------------------------------------------------

-- 实时相逢（参考 ForeverGuide 稀有怪提示）：姓名板出现时，单位在名录里就计入
-- frame.nearby（进入/离开成对事件维护的实时集合）。
-- 姓名板证据（含寻访命中）：进"在附近"实时集合
function SmallWorld_NoteNearby(name, token)
	if frame and frame.batchActive then
		AddHit(name); -- 去重后计入本批
	end
	if not frame or not frame.nearby then
		return;
	end
	if token then
		frame.plateNames[token] = name;
	end
	local upper = strupper(name);
	if frame.nearby[upper] ~= nil then
		return;
	end
	local wasEmpty = next(frame.nearby) == nil;
	frame.nearby[upper] = name;
	-- 提示策略：只在 0→1 时音效+聊天行（画面由胶囊数字承担，宽横幅已移除）；之后的新面孔完全静默
	if wasEmpty then
		PlayAlertSound();
		Msg("ff2020", "相逢 |cffff6060%s|r 出现在附近！", "Small world! |cffff6060%s|r just showed up!", name);
	end
	SmallWorld_UpdatePill();
	SmallWorld_RefreshSubTabs(); -- 在附近集合变了，子页签跟着当前视图重算
	if frame:IsShown() and frame.filter == "found" then
		SmallWorld_ApplyFilter();
	end
end

-- 胶囊：附近故人数量的实时小指示器。有人时显示，点开主窗口，无人自动隐藏
function SmallWorld_UpdatePill()
	if not frame or not frame.pill then
		return;
	end
	-- 胶囊和框体共用同一份数据源：在附近集合（frame.nearby）
	local n = 0;
	for _ in pairs(frame.nearby or {}) do
		n = n + 1;
	end
	frame.pillCount = n;
	frame.pillText:SetText(T("故人 %d", "Faces %d"):format(n));
	frame.pill:Show(); -- 永久可见：有人显示人数，没人显示 故人 0
end

------------------------------------------------------------------------
-- 界面
------------------------------------------------------------------------

-- 行高、编号列、删除按钮都跟着字号走；字号等于基准字号时和最初的固定布局一致（26 / 38 / 44）
local function RowHeight()
	return db.fontSize + baseFontSize + 2;
end

local function LabelX()
	return math.floor(8 + 30 * db.fontSize / baseFontSize);
end

local function DelWidth()
	return math.max(44, 2 * db.fontSize + 20);
end

-- 名单行右侧三槽位（标签/备注/删除）：宽度按行宽百分比、字号兜底；缝隙也按百分比
local function SlotWidth(rowW)
	return math.max(math.floor(rowW * 0.12 + 0.5), DelWidth());
end
local function SlotGap(rowW)
	return math.max(math.floor(rowW * 0.01 + 0.5), 6);
end
local function TagZone(rowW)
	return math.max(math.floor(rowW * 0.14 + 0.5), 56);
end

local function LabelWidth(rowW)
	-- 简洁模式：整行宽度都给名字
	if frame and frame.compact then
		return rowW - LabelX();
	end
	-- 名字列 = 行宽 - 序号列 - 三槽位（标签/备注/删除）及其缝隙 - 标签预留区
	return rowW - LabelX() - (2 * SlotWidth(rowW) + 3 * SlotGap(rowW)) - TagZone(rowW);
end

-- 名单里的文字沿用 GameFontHighlight 的字体和描边，只换成设置的字号
local function SetListFont(fontString)
	local path, _, flags = GameFontHighlight:GetFont();
	fontString:SetFont(path, db.fontSize, flags);
end

-- 整页布局：所有间距位置随字号比例重排（定义在 CreateUI 之后），主窗口尺寸仍归用户拖动
local LayoutPanel;

-- 把字号设置应用到整个面板：面板文字按 db.fontSize/baseFontSize 等比缩放，
-- 按钮高度跟随行高、宽度等比（名单行不在这步，RefreshRows 直接用 db.fontSize）。
-- 战斗中安全按钮的尺寸不能动，StepFontSize 会推迟这步
local function ApplyPanelScale()
	if not frame or not frame.scaledTexts then
		return;
	end
	local k = db.fontSize / baseFontSize;
	for _, item in ipairs(frame.scaledTexts) do
		local fs, base = item[1], item[2];
		local path, _, flags = fs:GetFont();
		fs:SetFont(path, math.floor(base * k + 0.5), flags);
	end
	for _, item in ipairs(frame.scaledFrames) do
		local obj, baseW, baseH = item[1], item[2], item[3];
		if baseW then
			obj:SetWidth(math.max(math.floor(baseW * k + 0.5), 20));
		end
		obj:SetHeight(math.max(math.floor(baseH * k + 0.5), 16));
	end
	-- 输入框高度跟行高走（宽度归窗口缩放逻辑管）
	if frame.inputWrap then
		frame.inputWrap:SetHeight(RowHeight() + 2);
	end
	if frame.inputBox then
		frame.inputBox:SetHeight(RowHeight() - 2);
	end
end

-- 设置按钮配色：primary = 砖红（主按钮/选中项），否则皮革棕
local function SetButtonPrimary(btn, primary)
	btn.normalColor = primary and BRICK or BTN_N;
	btn.hoverColor = primary and SCAN_H or BTN_H;
	btn.labelRest = primary and IVORY or IVORY_SOFT;
	btn.labelHover = primary and IVORY or {1.0, 0.98, 0.92};
	btn.bg:SetVertexColor(btn.normalColor[1], btn.normalColor[2], btn.normalColor[3], 1);
	btn.label:SetTextColor(unpack(btn.labelRest));
end

-- 通用按钮：圆角底板 + 悬停变色；配色存在按钮自己的字段上，之后可用 SetButtonPrimary 切换
local function CreateStyledButton(parent, text, primary, width, secureName, height)
	local btn;
	if secureName then
		-- 页签这类"用户物理点击跑宏"的按钮用 Insecure 模板（Secure 模板的宏派发
		-- 对物理点击无效——实测）；被 /click 驱动的按钮仍需 Secure 模板
		btn = CreateFrame("Button", secureName, parent, "InsecureActionButtonTemplate");
	else
		btn = CreateFrame("Button", nil, parent);
	end
	btn:SetSize(width, height or 26);

	local bg = Rounded(btn, "BACKGROUND", BTN_N, 1);
	bg:SetAllPoints(true);
	local border = RoundedBorder(btn, "BORDER", BROWN, 0.35);
	border:SetAllPoints(true);
	btn.bg = bg;

	local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	label:SetPoint("CENTER");
	btn:SetFontString(label);
	btn:SetText(text);
	btn.label = label;

	btn:SetScript("OnEnter", function(self)
		self.bg:SetVertexColor(self.hoverColor[1], self.hoverColor[2], self.hoverColor[3], 1);
		self.label:SetTextColor(unpack(self.labelHover));
	end);
	btn:SetScript("OnLeave", function(self)
		self.bg:SetVertexColor(self.normalColor[1], self.normalColor[2], self.normalColor[3], 1);
		self.label:SetTextColor(unpack(self.labelRest));
	end);
	SetButtonPrimary(btn, primary);

	return btn;
end

function SmallWorld_RefreshRows()
	if not frame then
		return;
	end
	local child = frame.rowsChild;

	for _, row in ipairs(rows) do
		row:Hide();
		row:SetParent(nil);
	end
	wipe(rows);

	-- 显示倒序：最后添加的排最前（扫描链的顺序不受影响，仍是名录先后）
	local pos = 0;
	for i = #db.names, 1, -1 do
		local name = db.names[i];
		pos = pos + 1;
		local row = CreateFrame("Frame", nil, child);
		local rowW = math.max(child:GetWidth(), 120);
		local rowH = RowHeight();
		row:SetSize(rowW, rowH);
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -((pos - 1) * rowH));
		row.index = pos;
		row.name = name;

		-- 行悬停高亮（深棕淡染）
		local hl = Rounded(row, "BACKGROUND", BROWN, 1);
		hl:SetAllPoints(true);
		hl:SetAlpha(0);

		local num = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		num:SetPoint("LEFT", row, "LEFT", 8, 0);
		num:SetWidth(LabelX() - 12);
		num:SetJustifyH("LEFT");
		num:SetTextColor(unpack(BROWN_FAINT));
		num:SetText(pos .. ".");
		SetListFont(num);
		row.num = num;

		local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		label:SetPoint("LEFT", row, "LEFT", LabelX(), 0);
		label:SetWidth(LabelWidth(rowW));
		label:SetJustifyH("LEFT");
		label:SetWordWrap(false); -- 名字超宽直接截断，不换行挤进下一行
		label:SetTextColor(unpack(BROWN));
		SetListFont(label);
		row.label = label;
		local tagText = db.nameTags and db.nameTags[name];
		-- 标签固定占右侧第三格（备注左边），右对齐：字号再大也不会叠到备注/删除上
		row.tagText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		row.tagText:SetPoint("RIGHT", row, "RIGHT", -(2 * SlotWidth(rowW) + 3 * SlotGap(rowW) + 6), 0);
		row.tagText:SetJustifyH("RIGHT");
		if tagText then
			row.tagText:SetText(TagColoredText(tagText, tagText));
			row.tagText:SetTextColor(unpack(BROWN));
		else
			-- 未挂标签也露出占位：名单里的标签下拉入口要看得见
			row.tagText:SetText(T("标签", "Tag"));
			row.tagText:SetTextColor(unpack(BROWN_FAINT));
		end
		SetListFont(row.tagText);
		-- 点标签文字弹下拉选标签 / 右键直接清除；要盖在选中区之上，否则点不到
		row.tagBtn = CreateFrame("Button", nil, row);
		row.tagBtn:SetSize(math.max(row.tagText:GetWidth() + 12, 24), rowH - 6);
		row.tagBtn:SetPoint("RIGHT", row, "RIGHT", -(2 * SlotWidth(rowW) + 3 * SlotGap(rowW)), 0);
		row.tagBtn:SetFrameLevel(row:GetFrameLevel() + 2);
		Rounded(row.tagBtn, "BACKGROUND", INPUT_TINT, 0.55):SetAllPoints(true); -- 比羊皮纸略深的底
		row.tagBtn:EnableMouse(true);
		row.tagBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp");
		row.tagBtn:SetScript("OnClick", function(b, button)
			if button == "RightButton" then
				SmallWorld_SetRowTagNamed(name, nil);
				row.tagText:SetText(T("标签", "Tag"));
				row.tagText:SetTextColor(unpack(BROWN_FAINT));
				SmallWorld_RefreshSubTabs();
			else
				SmallWorld_OpenTagMenu(name, b);
			end
		end);
		label:SetTextColor(unpack(BROWN));
		label:SetText(name);

		-- 行点击按钮：InsecureActionButtonTemplate + type=macro（ForeverGuide "设为目标"
		-- 同款写法，本机实测可用；SecureActionButtonTemplate 的宏派发对物理点击无效——实测）

		-- 点击选中目标：ForeverGuide 同款（本机实测可用）——InsecureActionButtonTemplate
		-- + /targetexact 名字宏。TargetUnit(令牌) 在这台客户端是暴雪专享调用，会弹"插件被禁用"框
		local pick = CreateFrame("Button", nil, row, "InsecureActionButtonTemplate");
		pick:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0);
		-- 简洁模式整行都是选中热区；详细模式给右侧三槽位让位
		pick:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -(frame.compact and 0 or (2 * SlotWidth(rowW) + 3 * SlotGap(rowW))), 0);
		pick:RegisterForClicks("LeftButtonUp");
		pick:SetAttribute("type", "macro");
		pick:SetAttribute("useOnKeyDown", false);
		-- 战斗中属性写不进去：脱战后 PLAYER_REGEN_ENABLED 会触发 rowsDirty 重建补上
		if not InCombatLockdown() then
			pick:SetAttribute("macrotext", "/targetexact " .. name:gsub("[\r\n]", " "));
		end
		pick:SetScript("OnEnter", function()
			hl:SetAlpha(0.10);
			GameTooltip:SetOwner(pick, "ANCHOR_RIGHT");
			GameTooltip:SetText(InCombatLockdown() and T("战斗结束后点击生效", "Click takes effect after combat") or T("点击选中该目标", "Click to target"), 0.96, 0.80, 0.40, 1);
			GameTooltip:Show();
		end);
		pick:SetScript("OnLeave", function()
			hl:SetAlpha(0);
			GameTooltip:Hide();
		end);

		-- 备注按钮：悬停提示渲染后的备注，点击打开编辑器；有备注时文字变亮
		local hasNote = db.notes and db.notes[name];
		local noteBtn = CreateFrame("Button", nil, row);
		noteBtn:SetSize(SlotWidth(rowW), rowH - 6);
		noteBtn:SetPoint("RIGHT", row, "RIGHT", -(SlotWidth(rowW) + 2 * SlotGap(rowW)), 0);
		noteBtn:EnableMouse(true);
		noteBtn:RegisterForClicks("LeftButtonUp");
		Rounded(noteBtn, "BACKGROUND", INPUT_TINT, 0.55):SetAllPoints(true); -- 比羊皮纸略深的底
		local noteText = noteBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		noteText:SetPoint("CENTER");
		noteText:SetText(T("备注", "Note"));
		noteText:SetTextColor(unpack(hasNote and BROWN or BROWN_FAINT));
		SetListFont(noteText);
		noteBtn:SetScript("OnEnter", function()
			noteText:SetTextColor(unpack(BROWN));
			hl:SetAlpha(0.10);
			GameTooltip:SetOwner(noteBtn, "ANCHOR_LEFT");
			local rendered = SmallWorld_NoteRenderName(name);
			GameTooltip:SetText(T("备注", "Note"), 0.96, 0.80, 0.40, 1);
			if rendered then
				GameTooltip:AddLine(rendered, 1, 1, 1, 1);
			else
				GameTooltip:AddLine(T("点击添加备注", "Click to add a note"), 0.8, 0.8, 0.8, 1);
			end
			GameTooltip:Show();
		end);
		noteBtn:SetScript("OnLeave", function()
			noteText:SetTextColor(unpack(hasNote and BROWN or BROWN_FAINT));
			hl:SetAlpha(0);
			GameTooltip:Hide();
		end);
		noteBtn:SetScript("OnClick", function()
			SmallWorld_OpenNoteEditor(name);
		end);

		-- 删除两段确认：第一次点变"确认"（红底醒目），再点才真删；鼠标移开复原
		local del = CreateFrame("Button", nil, row);
		del:SetFrameLevel(row:GetFrameLevel() + 2);
		del:SetSize(SlotWidth(rowW), rowH - 6);
		del:SetPoint("RIGHT", row, "RIGHT", -SlotGap(rowW), 0);
		Rounded(del, "BACKGROUND", INPUT_TINT, 0.55):SetAllPoints(true); -- 比羊皮纸略深的底（确认态的红底盖在它上面）
		local delText = del:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		delText:SetPoint("CENTER");
		del:SetFontString(delText);
		delText:SetText(T("删除", "Del"));
		delText:SetTextColor(unpack(BROWN_FAINT));
		SetListFont(delText);
		del:EnableMouse(true);
		del:RegisterForClicks("LeftButtonUp");
		local delArm = Rounded(del, "BACKGROUND", BRICK, 0.9);
		delArm:SetAllPoints(true);
		delArm:SetAlpha(0);
		local delArmed = false;
		del:SetScript("OnEnter", function()
			delText:SetTextColor(unpack(BRICK));
			hl:SetAlpha(0.18);
		end);
		del:SetScript("OnLeave", function()
			delText:SetTextColor(unpack(BROWN_FAINT));
			hl:SetAlpha(0);
			if delArmed then
				delArmed = false;
				delText:SetText(T("删除", "Del"));
				delArm:SetAlpha(0);
			end
		end);
		del:SetScript("OnClick", function()
			if not delArmed then
				delArmed = true;
				delText:SetText(T("确认", "Sure?"));
				delText:SetTextColor(1, 0.96, 0.85);
				delArm:SetAlpha(0.9);
				return;
			end
			SmallWorld_Remove(name);
		end);

		if frame.compact then
			-- 简洁模式：只展示名字，右侧三槽位整列隐藏
			row.tagBtn:Hide();
			row.tagText:Hide();
			noteBtn:Hide();
			del:Hide();
		end

		rows[#rows + 1] = row;
	end

	SmallWorld_RefreshSubTabs();
	if frame.RefreshTagList then
		frame.RefreshTagList(); -- 行重建时同步设置页的标签列表（选中态/名字可能变了）
	end
	SmallWorld_ApplyFilter();
end

-- 调名单字号（- / + 各 1 号），存在 db.fontSize；面板和名单一起重排
function SmallWorld_StepFontSize(delta)
	db.fontSize = math.max(8, math.min(32, db.fontSize + delta));
	if InCombatLockdown() then
		frame.panelDirty = true; -- 战斗中按钮尺寸不能动，脱战后重排
		frame.rowsDirty = true;
		return;
	end
	ApplyPanelScale();
	LayoutPanel();
	SmallWorld_RefreshRows();
end

-- 标签过滤子页签：动态收集名单在用的标签，首位「全部」；无标签或设置页时整行隐藏
function SmallWorld_RefreshSubTabs()
	if not frame or not frame.subTabBar then
		return;
	end
	for _, o in ipairs({ frame.subTabBar:GetChildren() }) do
		o:Hide();
		o:SetParent(nil);
	end
	local seen, order = {}, {};
	for _, name in ipairs(db.names) do
		-- 按当前视图动态收集：在附近视图只统计实时集合里的人
		if frame.filter ~= "found" or (frame.nearby and frame.nearby[strupper(name)] ~= nil) then
			local tag = db.nameTags and db.nameTags[name];
			if tag and not seen[tag] then
				seen[tag] = true;
				order[#order + 1] = tag;
			end
		end
	end
	-- 过滤中的标签在新视图没人用了：自动解除，别让名单空转
	local filterReset = false;
	if frame.tagFilter and not seen[frame.tagFilter] then
		frame.tagFilter = nil;
		filterReset = true;
	end
	local wasShown = frame.subTabBar:IsShown();
	frame.subTabBar:SetShown(frame.activePage ~= "settings" and not frame.compact and #order > 0); -- 简洁模式：纯名单，标签页签一并隐藏
	if wasShown ~= frame.subTabBar:IsShown() and not InCombatLockdown() then
		LayoutPanel(); -- 子页签行出现/消失，名单区要跟着挪
	end
	if filterReset then
		SmallWorld_ApplyFilter();
	end
	if #order == 0 then
		return;
	end
	local k = db.fontSize / baseFontSize;
	local x = 0;
	local function chip(label, colored, active, onClick)
		local b = CreateFrame("Button", nil, frame.subTabBar);
		b:SetPoint("LEFT", frame.subTabBar, "LEFT", x, 0);
		b:SetHeight(math.floor(18 * k + 0.5));
		local txt = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		txt:SetPoint("LEFT", 6, 0);
		txt:SetJustifyH("LEFT");
		txt:SetText(colored and TagColoredText(label, label) or label);
		txt:SetTextColor(unpack(BROWN));
		SetListFont(txt); -- 子页签文字也跟随字号设置
		b:SetFontString(txt);
		b:SetWidth(txt:GetWidth() + 14);
		if active then
			local bg = Rounded(b, "BACKGROUND", BROWN, 1);
			bg:SetAllPoints(true);
			bg:SetAlpha(0.18);
		end
		b:EnableMouse(true);
		b:RegisterForClicks("LeftButtonUp");
		b:SetScript("OnClick", onClick);
		x = x + b:GetWidth() + math.floor(10 * k + 0.5);
	end
	chip(T("全部", "All"), false, frame.tagFilter == nil, function()
		frame.tagFilter = nil;
		SmallWorld_RefreshSubTabs();
		SmallWorld_ApplyFilter();
	end);
	for _, tagName in ipairs(order) do
		local tag = tagName;
		chip(tag, true, frame.tagFilter == tag, function()
			-- 再点一次取消过滤（不能写 `x and nil or tag`——恒为 tag）
			if frame.tagFilter == tag then
				frame.tagFilter = nil;
			else
				frame.tagFilter = tag;
			end
			SmallWorld_RefreshSubTabs();
			SmallWorld_ApplyFilter();
		end);
	end
end

-- 行标签下拉菜单：列出全部自定义标签 + 清除；点外面/ESC 关闭
local tagMenuFrame, tagMenuShade;
function SmallWorld_OpenTagMenu(name, anchor)
	if not tagMenuFrame then
		tagMenuShade = CreateFrame("Button", "SmallWorldTagMenuShade", UIParent);
		tagMenuShade:SetFrameStrata("TOOLTIP");
		tagMenuShade:SetFrameLevel(900);
		tagMenuShade:EnableMouse(true);
		tagMenuShade:RegisterForClicks("AnyDown");
		tagMenuShade:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0);
		tagMenuShade:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, 0);
		tagMenuShade:SetScript("OnClick", function()
			tagMenuFrame:Hide();
		end);
		tagMenuFrame = CreateFrame("Frame", "SmallWorldTagMenu", UIParent);
		tagMenuFrame:SetFrameStrata("TOOLTIP");
		tagMenuFrame:SetFrameLevel(910);
		Rounded(tagMenuFrame, "BACKGROUND", {0.060, 0.055, 0.070}, 0.92):SetAllPoints(true);
		RoundedBorder(tagMenuFrame, "OVERLAY", {0.850, 0.680, 0.330}, 0.90):SetAllPoints(true);
		if UISpecialFrames then
			UISpecialFrames[#UISpecialFrames + 1] = "SmallWorldTagMenu";
		end
		tagMenuFrame:HookScript("OnHide", function()
			tagMenuShade:Hide();
		end);
	end
	-- 重建条目：每个自定义标签一项（标签色文字）+ 清除项
	for _, o in ipairs({ tagMenuFrame:GetChildren() }) do
		o:Hide();
		o:SetParent(nil);
	end
	local y = 8;
	local maxW = 110;
	local items = {}; -- 统一宽度用：菜单算出最终宽度后，让每项跟菜单等宽
	local menuK = db.fontSize / baseFontSize;
	local function menuItem(text, hex, onClick)
		local h = math.max(math.floor(22 * menuK + 0.5), db.fontSize + 10);
		local item = CreateFrame("Button", nil, tagMenuFrame);
		item:SetHeight(h);
		item:SetPoint("TOPLEFT", tagMenuFrame, "TOPLEFT", 6, -y);
		local txt = item:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		txt:SetPoint("LEFT", 8, 0);
		txt:SetJustifyH("LEFT");
		txt:SetText(hex and TagColoredText(text, text) or text);
		txt:SetTextColor(unpack(hex and BROWN or BROWN_FAINT));
		SetListFont(txt); -- 菜单文字跟随字号设置
		item:SetFontString(txt);
		item:SetWidth(txt:GetWidth() + 16);
		items[#items + 1] = item;
		item:EnableMouse(true);
		item:RegisterForClicks("LeftButtonUp");
		-- 悬停高亮：菜单底是近黑色，淡棕看不出来，用米亮色叠加才明显
		local hover = Rounded(item, "BACKGROUND", {0.980, 0.940, 0.820}, 1);
		hover:SetAllPoints(true);
		hover:SetAlpha(0);
		item:SetScript("OnEnter", function()
			hover:SetAlpha(0.22);
		end);
		item:SetScript("OnLeave", function()
			hover:SetAlpha(0);
		end);
		item:SetScript("OnClick", onClick);
		if txt:GetWidth() + 32 > maxW then
			maxW = txt:GetWidth() + 32;
		end
		y = y + h + 4;
	end
	for _, ct in ipairs(GetTagList()) do
		local tag = ct.name;
		menuItem(tag, true, function()
			SmallWorld_SetRowTagNamed(name, tag);
			SmallWorld_RefreshRows();
			tagMenuFrame:Hide();
		end);
	end
	menuItem(T("清除标签", "Clear tag"), false, function()
		SmallWorld_SetRowTagNamed(name, nil);
		SmallWorld_RefreshRows();
		tagMenuFrame:Hide();
	end);
	tagMenuFrame:SetWidth(maxW);
	tagMenuFrame:SetHeight(y + 6);
	for _, it in ipairs(items) do
		it:SetWidth(maxW - 12); -- 悬停底跟菜单等宽（左右各缩进 6），不割裂
	end
	tagMenuFrame:ClearAllPoints();
	tagMenuFrame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -2, -4);
	tagMenuShade:Show();
	tagMenuFrame:Show();
end

-- 重逢音效选择弹窗：列出提示类候选，点条目 = 选中并试听；点外面/ESC 关闭
local soundMenuFrame, soundMenuShade;
function SmallWorld_OpenSoundMenu(anchor, onPick)
	if not soundMenuFrame then
		soundMenuShade = CreateFrame("Button", "SmallWorldSoundMenuShade", UIParent);
		soundMenuShade:SetFrameStrata("TOOLTIP");
		soundMenuShade:SetFrameLevel(900);
		soundMenuShade:EnableMouse(true);
		soundMenuShade:RegisterForClicks("AnyDown");
		soundMenuShade:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0);
		soundMenuShade:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, 0);
		soundMenuShade:SetScript("OnClick", function()
			soundMenuFrame:Hide();
		end);
		soundMenuFrame = CreateFrame("Frame", "SmallWorldSoundMenu", UIParent);
		soundMenuFrame:SetFrameStrata("TOOLTIP");
		soundMenuFrame:SetFrameLevel(910);
		Rounded(soundMenuFrame, "BACKGROUND", {0.060, 0.055, 0.070}, 0.92):SetAllPoints(true);
		RoundedBorder(soundMenuFrame, "OVERLAY", {0.850, 0.680, 0.330}, 0.90):SetAllPoints(true);
		if UISpecialFrames then
			UISpecialFrames[#UISpecialFrames + 1] = "SmallWorldSoundMenu";
		end
		soundMenuFrame:HookScript("OnHide", function()
			soundMenuShade:Hide();
		end);
	end
	for _, o in ipairs({ soundMenuFrame:GetChildren() }) do
		o:Hide();
		o:SetParent(nil);
	end
	local y = 8;
	local maxW = 110;
	local items = {};
	local menuK = db.fontSize / baseFontSize;
	local function addMenuItem(label, dim, onClick)
		local h = math.max(math.floor(22 * menuK + 0.5), db.fontSize + 10);
		local item = CreateFrame("Button", nil, soundMenuFrame);
		item:SetHeight(h);
		item:SetPoint("TOPLEFT", soundMenuFrame, "TOPLEFT", 6, -y);
		local txt = item:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		txt:SetPoint("LEFT", 8, 0);
		txt:SetJustifyH("LEFT");
		txt:SetText(label);
		txt:SetTextColor(unpack(dim and BROWN_FAINT or IVORY)); -- 「无」保留弱化，其余亮字
		SetListFont(txt);
		item:SetFontString(txt);
		item:SetWidth(txt:GetWidth() + 16);
		items[#items + 1] = item;
		item:EnableMouse(true);
		item:RegisterForClicks("LeftButtonUp");
		local hover = Rounded(item, "BACKGROUND", {0.980, 0.940, 0.820}, 1);
		hover:SetAllPoints(true);
		hover:SetAlpha(0);
		item:SetScript("OnEnter", function()
			hover:SetAlpha(0.22);
		end);
		item:SetScript("OnLeave", function()
			hover:SetAlpha(0);
		end);
		item:SetScript("OnClick", onClick);
		if txt:GetWidth() + 32 > maxW then
			maxW = txt:GetWidth() + 32;
		end
		y = y + h + 4;
	end
	-- 「无」固定顶部：选了它，重逢不放音效
	addMenuItem(T("无", "None"), true, function()
		onPick("NONE");
		soundMenuFrame:Hide();
	end);
	for _, key in ipairs(CollectAlertSounds()) do
		local h = math.max(math.floor(22 * menuK + 0.5), db.fontSize + 10);
		local item = CreateFrame("Button", nil, soundMenuFrame);
		item:SetHeight(h);
		item:SetPoint("TOPLEFT", soundMenuFrame, "TOPLEFT", 6, -y);
		local txt = item:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		txt:SetPoint("LEFT", 8, 0);
		txt:SetJustifyH("LEFT");
		txt:SetText(key);
		txt:SetTextColor(unpack(IVORY)); -- 近黑弹层上的选项用亮字（深棕几乎看不见）
		SetListFont(txt);
		item:SetFontString(txt);
		item:SetWidth(txt:GetWidth() + 16);
		items[#items + 1] = item;
		item:EnableMouse(true);
		item:RegisterForClicks("LeftButtonUp");
		local hover = Rounded(item, "BACKGROUND", {0.980, 0.940, 0.820}, 1);
		hover:SetAllPoints(true);
		hover:SetAlpha(0);
		item:SetScript("OnEnter", function()
			hover:SetAlpha(0.22);
		end);
		item:SetScript("OnLeave", function()
			hover:SetAlpha(0);
		end);
		item:SetScript("OnClick", function()
			onPick(key);
			PlaySound(SOUNDKIT and SOUNDKIT[key] or 8959, "Master"); -- 选中即试听
			soundMenuFrame:Hide();
		end);
		if txt:GetWidth() + 32 > maxW then
			maxW = txt:GetWidth() + 32;
		end
		y = y + h + 4;
	end
	soundMenuFrame:SetWidth(maxW);
	soundMenuFrame:SetHeight(y + 6);
	for _, it in ipairs(items) do
		it:SetWidth(maxW - 12);
	end
	soundMenuFrame:ClearAllPoints();
	soundMenuFrame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4);
	soundMenuShade:Show();
	soundMenuFrame:Show();
end

-- 通用选择弹窗（设置页下拉用）：entries = { { label, value }, ... }，点条目回调 onPick(value)；
-- 点外面/ESC 关闭。结构和音效菜单一致（近黑底 + 米亮悬停 + 文字随字号）
local choiceMenuFrame, choiceMenuShade;
function SmallWorld_OpenChoiceMenu(anchor, entries, onPick)
	if not choiceMenuFrame then
		choiceMenuShade = CreateFrame("Button", "SmallWorldChoiceMenuShade", UIParent);
		choiceMenuShade:SetFrameStrata("TOOLTIP");
		choiceMenuShade:SetFrameLevel(900);
		choiceMenuShade:EnableMouse(true);
		choiceMenuShade:RegisterForClicks("AnyDown");
		choiceMenuShade:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0);
		choiceMenuShade:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, 0);
		choiceMenuShade:SetScript("OnClick", function()
			choiceMenuFrame:Hide();
		end);
		choiceMenuFrame = CreateFrame("Frame", "SmallWorldChoiceMenu", UIParent);
		choiceMenuFrame:SetFrameStrata("TOOLTIP");
		choiceMenuFrame:SetFrameLevel(910);
		Rounded(choiceMenuFrame, "BACKGROUND", {0.060, 0.055, 0.070}, 0.92):SetAllPoints(true);
		RoundedBorder(choiceMenuFrame, "OVERLAY", {0.850, 0.680, 0.330}, 0.90):SetAllPoints(true);
		if UISpecialFrames then
			UISpecialFrames[#UISpecialFrames + 1] = "SmallWorldChoiceMenu";
		end
		choiceMenuFrame:HookScript("OnHide", function()
			choiceMenuShade:Hide();
		end);
	end
	for _, o in ipairs({ choiceMenuFrame:GetChildren() }) do
		o:Hide();
		o:SetParent(nil);
	end
	local y = 8;
	local maxW = 110;
	local items = {};
	local menuK = db.fontSize / baseFontSize;
	for _, entry in ipairs(entries) do
		local h = math.max(math.floor(22 * menuK + 0.5), db.fontSize + 10);
		local item = CreateFrame("Button", nil, choiceMenuFrame);
		item:SetHeight(h);
		item:SetPoint("TOPLEFT", choiceMenuFrame, "TOPLEFT", 6, -y);
		local txt = item:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		txt:SetPoint("LEFT", 8, 0);
		txt:SetJustifyH("LEFT");
		txt:SetText(entry.label);
		txt:SetTextColor(unpack(IVORY)); -- 近黑弹层上的选项用亮字
		SetListFont(txt);
		item:SetFontString(txt);
		item:SetWidth(txt:GetWidth() + 16);
		items[#items + 1] = item;
		item:EnableMouse(true);
		item:RegisterForClicks("LeftButtonUp");
		local hover = Rounded(item, "BACKGROUND", {0.980, 0.940, 0.820}, 1);
		hover:SetAllPoints(true);
		hover:SetAlpha(0);
		item:SetScript("OnEnter", function()
			hover:SetAlpha(0.22);
		end);
		item:SetScript("OnLeave", function()
			hover:SetAlpha(0);
		end);
		item:SetScript("OnClick", function()
			onPick(entry.value);
			choiceMenuFrame:Hide();
		end);
		if txt:GetWidth() + 32 > maxW then
			maxW = txt:GetWidth() + 32;
		end
		y = y + h + 4;
	end
	choiceMenuFrame:SetWidth(maxW);
	choiceMenuFrame:SetHeight(y + 6);
	for _, it in ipairs(items) do
		it:SetWidth(maxW - 12);
	end
	choiceMenuFrame:ClearAllPoints();
	choiceMenuFrame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4);
	choiceMenuShade:Show();
	choiceMenuFrame:Show();
end

-- 按当前视图摆放名单行：全部，或只留"在附近"的人。
-- 只动行容器（普通框架）的显示和位置，战斗中也能切换
function SmallWorld_ApplyFilter()
	if not frame.rowsChild then
		return;
	end
	local child = frame.rowsChild;
	local isFound = frame.filter == "found";
	local shown = 0;
	frame.visibleNames = {};
	for _, row in ipairs(rows) do
		local tagOk = not frame.tagFilter or (db.nameTags and db.nameTags[row.name] == frame.tagFilter);
		local visible = (not isFound or frame.nearby[strupper(row.name)] ~= nil) and tagOk;
		row:SetShown(visible);
		if visible then
			shown = shown + 1;
			frame.visibleNames[shown] = row.name;
			row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -((shown - 1) * RowHeight()));
			row.num:SetText((isFound and shown or row.index) .. ".");
		end
	end
	child:SetHeight(math.max(shown * RowHeight() + 8, 1));
	if frame.compact then
		frame.countText:SetText(tostring(isFound and shown or #db.names)); -- 简洁模式：只显示数字
	else
		frame.countText:SetText(isFound and T("附近 %d 人", "%d nearby"):format(shown) or T("共 %d 人", "%d in total"):format(#db.names));
	end
	frame.emptyText:SetShown(isFound and shown == 0);
	SetButtonPrimary(frame.tabAll, not isFound);
	SetButtonPrimary(frame.tabFound, isFound);
	-- 战斗中滚动带安全按钮的列表会被客户端拦，不主动碰它
	if not InCombatLockdown() then
		frame.scrollFrame:SetVerticalScroll(0);
	end
end




local function SavePosition()
	if not frame then
		return;
	end
	local point, _, relPoint, x, y = frame:GetPoint(1);
	db.ui = db.ui or {};
	db.ui.point = point;
	db.ui.relPoint = relPoint;
	db.ui.x = x;
	db.ui.y = y;
	db.ui.w = frame:GetWidth();
	db.ui.h = frame:GetHeight();
end

local function CreateUI()
	if frame then
		return;
	end

	frame = CreateFrame("Frame", "SmallWorldFrame", UIParent);
	frame:SetResizable(true);
	-- 宽度上限放宽到屏幕宽的 80%（高度仍 820）；屏幕宽登录早期可能还没定准，进世界后再校准一次
	local maxW = math.floor(((GetScreenWidth and GetScreenWidth()) or 1024) * 0.8 + 0.5);
	frame.maxWindowWidth = maxW;
	-- 新客户端用 SetResizeBounds 取代了 SetMinResize/SetMaxResize（旧 API 已移除，调用会报 nil）
	if frame.SetResizeBounds then
		frame:SetResizeBounds(320, 420, maxW, 820);
	else
		frame:SetMinResize(320, 420);
		frame:SetMaxResize(maxW, 820);
	end
	frame:SetSize(db.ui and db.ui.w or 420, db.ui and db.ui.h or 520);
	frame:SetMovable(true);
	frame:EnableMouse(true);
	frame:SetClampedToScreen(true);
	frame:RegisterForDrag("LeftButton");
	frame:SetScript("OnDragStart", frame.StartMoving);
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing);
	frame:SetFrameStrata("DIALOG");
	frame:Hide();
	frame:HookScript("OnHide", SavePosition);
	-- ESC 关闭（该机制若被客户端移除则自动跳过，不报错）
	if UISpecialFrames then
		UISpecialFrames[#UISpecialFrames + 1] = "SmallWorldFrame";
	end

	if db.ui then
		frame:SetPoint(db.ui.point, UIParent, db.ui.relPoint, db.ui.x, db.ui.y);
	else
		frame:SetPoint("CENTER", UIParent, "CENTER", 140, 60);
	end

	-- 投影 + 羊皮纸面板
	local shadow = frame:CreateTexture(nil, "BACKGROUND");
	shadow:SetTexture(MEDIA .. "Shadow.png");
	shadow:SetPoint("TOPLEFT", frame, "TOPLEFT", -4, 2);
	shadow:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 4, -8);
	shadow:SetVertexColor(0, 0, 0, 0.5);

	Textured(frame, "BORDER", "Parchment.png", PSLICE):SetAllPoints(true);
	Textured(frame, "OVERLAY", "ParchmentBorder.png", PSLICE):SetAllPoints(true);

	-- 字号缩放登记表：面板上所有随 - / + 缩放的文字（{FontString, 原字号}）和按钮（{Button, 原宽, 原高}）
	frame.scaledTexts = {};
	frame.scaledFrames = {};
	local function RegText(fs, base)
		frame.scaledTexts[#frame.scaledTexts + 1] = { fs, base };
	end
	local function RegButton(btn, baseW, baseH)
		frame.scaledFrames[#frame.scaledFrames + 1] = { btn, baseW, baseH };
	end

	-- 静态文案登记表：切换语言时逐个重设文字（{区域, 中文, English}）
	frame.localeTexts = {};
	local function RegLocale(obj, zh, en)
		obj:SetText(T(zh, en));
		frame.localeTexts[#frame.localeTexts + 1] = { obj, zh, en };
	end

	-- 标题栏
	local title = frame:CreateFontString(nil, "OVERLAY", "SystemFont_Large");
	title:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -16);
	title:SetTextColor(unpack(BROWN));
	RegLocale(title, "江湖录", "Small World");
	frame.title = title;
	RegText(title, select(2, SystemFont_Large:GetFont()));

	frame.countText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	frame.countText:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -52, -20);
	frame.countText:SetWidth(90);
	frame.countText:SetJustifyH("RIGHT");
	frame.countText:SetTextColor(unpack(BROWN_FAINT));
	frame.countText:SetText("");
	RegText(frame.countText, baseFontSize);

	local close = CreateFrame("Button", nil, frame);
	close:SetSize(28, 28);
	close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -8);
	local closeText = close:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	closeText:SetPoint("CENTER");
	close:SetFontString(closeText);
	closeText:SetText("×");
	closeText:SetTextColor(unpack(BROWN_FAINT));
	close:SetScript("OnEnter", function()
		closeText:SetTextColor(unpack(BRICK));
	end);
	close:SetScript("OnLeave", function()
		closeText:SetTextColor(unpack(BROWN_FAINT));
	end);
	close:SetScript("OnClick", function()
		frame:Hide();
	end);
	frame.close = close;
	RegButton(close, 28, 28);
	RegText(closeText, baseFontSize);

	-- 收起：窗口缩回胶囊（附近有人时小胶囊还在，点击重新展开）
	local collapse = CreateStyledButton(frame, T("收起", "Hide"), false, 44);
	collapse:SetPoint("RIGHT", close, "LEFT", -4, 0);
	collapse:SetScript("OnClick", function()
		frame:Hide();
	end);
	RegLocale(collapse, "收起", "Hide");
	RegButton(collapse, 44, 28);
	RegText(collapse.label, baseFontSize);
	frame.collapse = collapse;

	-- 简洁/详细切换（收起右侧）：简洁=窗口收到最小宽、名单只留名字、人数只显示数字
	local compactBtn = CreateStyledButton(frame, T("简洁", "Mini"), false, 44);
	RegButton(compactBtn, 44, 26);
	RegText(compactBtn.label, baseFontSize);
	frame.compactBtn = compactBtn;
	local function CompactLabel()
		return frame.compact and T("详细", "Full") or T("简洁", "Mini");
	end
	if db.compact then
		frame.compact = true;
		compactBtn:SetText(CompactLabel());
	end
	compactBtn:SetScript("OnClick", function()
		frame.compact = not frame.compact;
		db.compact = frame.compact;
		if frame.compact then
			frame.wideW = frame:GetWidth();
			db.ui = db.ui or {};
			db.ui.wWide = math.floor(frame.wideW + 0.5);
			frame:SetWidth(320); -- 最短宽度
			db.ui.w = math.floor(frame:GetWidth() + 0.5); -- 简洁宽度也存进 db.ui.w：/reload 不走关窗流程，不存会按旧宽窗口尺寸恢复
			compactBtn:SetText(CompactLabel());
		else
			frame:SetWidth(frame.wideW or (db.ui and db.ui.wWide) or 420);
			compactBtn:SetText(CompactLabel());
			db.ui = db.ui or {};
			db.ui.w = math.floor(frame:GetWidth() + 0.5);
		end
		if InCombatLockdown() then
			frame.panelDirty = true; -- 战斗中不动布局，脱战后重排
			frame.rowsDirty = true;
		else
			LayoutPanel();
			SmallWorld_RefreshRows();
		end
		SmallWorld_ApplyCompact();
	end);

	-- 左侧菜单栏：名单 / 设置（竖排样式按钮，右缘一条细分隔线）
	local menuBar = CreateFrame("Frame", nil, frame);
	menuBar:SetSize(36, 200);
	menuBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -50);
	local menuSep = menuBar:CreateTexture(nil, "OVERLAY");
	menuSep:SetColorTexture(LIGHTBROWN[1], LIGHTBROWN[2], LIGHTBROWN[3], 0.45);
	menuSep:SetWidth(1);
	menuSep:SetPoint("TOPRIGHT", menuBar, "TOPRIGHT", -1, 0);
	menuSep:SetPoint("BOTTOMRIGHT", menuBar, "BOTTOMRIGHT", -1, 0);
	local btnList = CreateStyledButton(menuBar, T("名单", "List"), true, 46, nil, 34);
	btnList:SetPoint("TOPLEFT", menuBar, "TOPLEFT", 5, 12);
	btnList:SetScript("OnClick", function()
		frame.activePage = "list";
		SmallWorld_SwitchPage();
	end);
	frame.btnList = btnList;
	frame.btnListText = btnList.label;
	local btnSettings = CreateStyledButton(menuBar, T("设置", "Options"), false, 46, nil, 34);
	btnSettings:SetPoint("TOPLEFT", btnList, "BOTTOMLEFT", 0, 12);
	btnSettings:SetScript("OnClick", function()
		frame.activePage = "settings";
		SmallWorld_SwitchPage();
	end);
	frame.btnSettings = btnSettings;
	frame.btnSettingsText = btnSettings.label;
	RegButton(btnList, 46, 34);
	RegText(btnList.label, baseFontSize);
	RegButton(btnSettings, 46, 34);
	RegText(btnSettings.label, baseFontSize);
	RegLocale(btnList, "名单", "List");
	RegLocale(btnSettings, "设置", "Options");
	frame.menuBar = menuBar;
	frame.activePage = "list";

	-- 设置面板：字号/语言行 + 标签管理区 + 音效行（中间分隔线，互斥显示于名单内容）
	local settingsPanel = CreateFrame("Frame", nil, frame);
	settingsPanel:SetSize(frame:GetWidth() - 52, 270);
	settingsPanel:SetPoint("TOPLEFT", frame, "TOPLEFT", 52, -56);
	settingsPanel:Hide(); -- 首次加载只显示名单；点左侧「设置」才出现（否则两页内容叠在一起）
	frame.settingsPanel = settingsPanel;

	-- 设置内容：字号
	local settingsFontLabel = settingsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	settingsFontLabel:SetPoint("TOPLEFT", settingsPanel, "TOPLEFT", 10, -14);
	RegText(settingsFontLabel, baseFontSize); -- 设置页文字也吃字号设置
	settingsFontLabel:SetTextColor(unpack(BROWN_DIM));
	RegLocale(settingsFontLabel, "缩放", "Scale");
	local settingsMinus = CreateStyledButton(settingsPanel, "-", false, 26);
	settingsMinus:SetPoint("LEFT", settingsFontLabel, "RIGHT", 8, 0);
	settingsMinus:SetScript("OnClick", function()
		SmallWorld_StepFontSize(-1);
	end);
	local settingsPlus = CreateStyledButton(settingsPanel, "+", false, 26);
	settingsPlus:SetPoint("LEFT", settingsMinus, "RIGHT", 8, 0);
	settingsPlus:SetScript("OnClick", function()
		SmallWorld_StepFontSize(1);
	end);
	frame.settingsFontLabel = settingsFontLabel;
	frame.settingsMinus = settingsMinus;
	frame.settingsPlus = settingsPlus;
	RegButton(settingsMinus, 26, 26);
	RegText(settingsMinus.label, baseFontSize);
	RegButton(settingsPlus, 26, 26);
	RegText(settingsPlus.label, baseFontSize);

	-- 语言：紧跟在「+」后面，与缩放同一行；LEFT 链自动垂直居中
	local langLabel = settingsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	langLabel:SetPoint("LEFT", settingsPlus, "RIGHT", 20, 0);
	langLabel:SetTextColor(unpack(BROWN_DIM));
	RegLocale(langLabel, "语言", "Language");
	RegText(langLabel, baseFontSize);
	local langSelBtn = CreateStyledButton(settingsPanel, "", false, 100, nil, 22);
	langSelBtn:SetPoint("LEFT", langLabel, "RIGHT", 8, 0);
	RegButton(langSelBtn, 100, 22);
	RegText(langSelBtn.label, baseFontSize);
	local function LangModeLabel(mode)
		if mode == "zh" then
			return "中文";
		elseif mode == "en" then
			return "English";
		end
		return T("跟随客户端", "Follow client");
	end
	local function CurrentLangMode()
		return (db.locale == "zh" or db.locale == "en") and db.locale or nil;
	end
	langSelBtn:SetText(LangModeLabel(CurrentLangMode()));
	langSelBtn:SetScript("OnClick", function()
		SmallWorld_OpenChoiceMenu(langSelBtn, {
			{ label = T("跟随客户端", "Follow client"), value = "auto" },
			{ label = "中文", value = "zh" },
			{ label = "English", value = "en" },
		}, function(value)
			if value == "auto" then
				db.locale = nil; -- 不能写 (value=="auto") and nil or value——恒不等于 nil
			else
				db.locale = value;
			end
			langSelBtn:SetText(LangModeLabel(CurrentLangMode()));
			frame.ApplyLocale();
		end);
	end);
	frame.langSelBtn = langSelBtn;
	frame.langLabel = langLabel;

	-- 分隔线：字号区和标签管理区之间
	local settingsSep = settingsPanel:CreateTexture(nil, "OVERLAY");
	settingsSep:SetColorTexture(LIGHTBROWN[1], LIGHTBROWN[2], LIGHTBROWN[3], 0.45);
	settingsSep:SetHeight(1);
	settingsSep:SetPoint("TOPLEFT", settingsPanel, "TOPLEFT", 10, -46);
	settingsSep:SetPoint("RIGHT", settingsPanel, "RIGHT", -10, 0);

	-- 设置内容：重逢音效行（上移：缩放行之下、标签管理区之上）
	local soundRow = CreateFrame("Frame", nil, settingsPanel);
	soundRow:SetPoint("TOPLEFT", settingsPanel, "TOPLEFT", 10, -52);
	soundRow:SetPoint("RIGHT", settingsPanel, "RIGHT", -10, 0);
	soundRow:SetHeight(24);
	RegButton(soundRow, 1, 24); -- 高度随字号；宽度被 RIGHT 锚点接管，SetSize 的宽度不生效
	-- 分隔线：重逢音效行与标签管理区之间
	local soundSep = settingsPanel:CreateTexture(nil, "OVERLAY");
	soundSep:SetColorTexture(LIGHTBROWN[1], LIGHTBROWN[2], LIGHTBROWN[3], 0.45);
	soundSep:SetHeight(1);
	soundSep:SetPoint("TOPLEFT", soundRow, "BOTTOMLEFT", 0, -4);
	soundSep:SetPoint("RIGHT", settingsPanel, "RIGHT", -10, 0);
	local soundLabel = settingsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	soundLabel:SetPoint("LEFT", soundRow, "LEFT", 0, 0);
	soundLabel:SetTextColor(unpack(BROWN_DIM));
	RegLocale(soundLabel, "重逢音效", "Reunion sound");
	RegText(soundLabel, baseFontSize);
	-- 试听贴行右缘、选择器吃掉中间全部剩余宽度：长名字（如 ALARM_CLOCK_WARNING）不外溢
	local soundAudBtn = CreateStyledButton(settingsPanel, T("试听", "Play"), false, 44, nil, 22);
	soundAudBtn:SetPoint("RIGHT", soundRow, "RIGHT", 0, 0);
	soundAudBtn:SetPoint("TOP", soundRow, "TOP", 0, 0);
	soundAudBtn:SetPoint("BOTTOM", soundRow, "BOTTOM", 0, 0);
	RegText(soundAudBtn.label, baseFontSize);
	RegLocale(soundAudBtn, "试听", "Play");
	local soundSelBtn = CreateStyledButton(settingsPanel, db.soundKey == "NONE" and T("无", "None") or (db.soundKey or "RAID_WARNING"), false, 150, nil, 22);
	soundSelBtn:SetPoint("LEFT", soundLabel, "RIGHT", 8, 0);
	soundSelBtn:SetPoint("RIGHT", soundAudBtn, "LEFT", -8, 0);
	soundSelBtn:SetPoint("TOP", soundRow, "TOP", 0, 0);
	soundSelBtn:SetPoint("BOTTOM", soundRow, "BOTTOM", 0, 0);
	RegText(soundSelBtn.label, baseFontSize);
	soundSelBtn:SetScript("OnClick", function()
		SmallWorld_OpenSoundMenu(soundSelBtn, function(key)
			db.soundKey = key;
			soundSelBtn:SetText(key == "NONE" and T("无", "None") or key);
		end);
	end);
	soundAudBtn:SetScript("OnClick", PlayAlertSound);
	frame.soundSelBtn = soundSelBtn;

	-- 设置内容：标签管理（参考游戏宏界面：上面列表点选，下面编辑名字/颜色）
	local tagMgrLabel = settingsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	tagMgrLabel:SetPoint("TOPLEFT", soundSep, "BOTTOMLEFT", 0, -12); -- 与缩放/重逢音效左对齐（分隔线左缘即 x=10）
	tagMgrLabel:SetTextColor(unpack(BROWN_DIM));
	RegLocale(tagMgrLabel, "标签管理", "Tags");
	RegText(tagMgrLabel, baseFontSize);
	-- 标签列表：分页容器（每页 10 条、一行两列），不用滚动
	local tagListChild = CreateFrame("Frame", nil, settingsPanel);
	tagListChild:SetSize(300, 100);
	tagListChild:SetPoint("TOPLEFT", tagMgrLabel, "BOTTOMLEFT", 0, -28);
	frame.tagListChild = tagListChild;

	-- 编辑行：色块（点开暴雪取色器）+ 名字输入框 + 保存 / 新建
	local tagColor = "ffcc6a"; -- 编辑器当前颜色（hex）
	local tagEditSwatch = CreateFrame("Button", nil, settingsPanel);
	tagEditSwatch:SetSize(20, 20);
	tagEditSwatch:SetPoint("TOPLEFT", settingsPanel, "TOPLEFT", 10, -188);
	local tagColorTex = tagEditSwatch:CreateTexture(nil, "OVERLAY");
	tagColorTex:SetAllPoints(true);
	local function SetTagColorHex(hex) -- 必须在 tagColorTex 声明之后定义，才能捕获到它
		tagColor = hex;
		tagColorTex:SetColorTexture(
			tonumber("0x" .. hex:sub(1, 2)) / 255,
			tonumber("0x" .. hex:sub(3, 4)) / 255,
			tonumber("0x" .. hex:sub(5, 6)) / 255, 1);
	end
	SetTagColorHex(tagColor);
	tagEditSwatch:SetScript("OnClick", function()
		if not (ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow and ColorPickerFrame.GetColorRGB) then
			return; -- 该客户端没有取色器就保持当前色
		end
		local prev = {
			r = tonumber("0x" .. tagColor:sub(1, 2)) / 255,
			g = tonumber("0x" .. tagColor:sub(3, 4)) / 255,
			b = tonumber("0x" .. tagColor:sub(5, 6)) / 255,
		};
		ColorPickerFrame:SetupColorPickerAndShow({
			r = prev.r, g = prev.g, b = prev.b,
			swatchFunc = function()
				local r, g, b = ColorPickerFrame:GetColorRGB();
				SetTagColorHex(("%02x%02x%02x"):format(
					math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5)));
			end,
			cancelFunc = function()
				SetTagColorHex(("%02x%02x%02x"):format(
					math.floor(prev.r * 255 + 0.5), math.floor(prev.g * 255 + 0.5), math.floor(prev.b * 255 + 0.5)));
			end,
		});
	end);
	local tagEditInput = CreateFrame("EditBox", nil, settingsPanel);
	tagEditInput:SetSize(92, 20);
	tagEditInput:SetPoint("LEFT", tagEditSwatch, "RIGHT", 6, 0);
	Rounded(tagEditInput, "BACKGROUND", INPUT_TINT, 1):SetAllPoints(true);
	tagEditInput:SetFontObject(GameFontHighlight);
	tagEditInput:SetTextColor(0, 0, 0, 1);
	tagEditInput:SetAutoFocus(false);
	tagEditInput:SetScript("OnEscapePressed", function(self) self:ClearFocus(); end);
	RegText(tagEditInput, baseFontSize);
	frame.tagEditInput = tagEditInput;
	local tagSaveBtn = CreateStyledButton(settingsPanel, T("保存", "Save"), false, 44, nil, 22);
	tagSaveBtn:SetPoint("LEFT", tagMgrLabel, "RIGHT", 12, 0); -- 与「标签管理」标题同一行
	-- 翻页：上一页 / 页码 / 下一页，放在保存右侧
	local tagPrevBtn = CreateStyledButton(settingsPanel, T("上一页", "Prev"), false, 46, nil, 22);
	tagPrevBtn:SetPoint("LEFT", tagSaveBtn, "RIGHT", 6, 0);
	local tagPageText = settingsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	tagPageText:SetPoint("LEFT", tagPrevBtn, "RIGHT", 4, 0);
	tagPageText:SetTextColor(unpack(BROWN));
	RegText(tagPageText, baseFontSize);
	local tagNextBtn = CreateStyledButton(settingsPanel, T("下一页", "Next"), false, 46, nil, 22);
	tagNextBtn:SetPoint("LEFT", tagPageText, "RIGHT", 4, 0);
	RegButton(tagSaveBtn, 44, 22);
	RegText(tagSaveBtn.label, baseFontSize);
	RegButton(tagPrevBtn, 46, 22);
	RegText(tagPrevBtn.label, baseFontSize);
	RegButton(tagNextBtn, 46, 22);
	RegText(tagNextBtn.label, baseFontSize);
	RegLocale(tagSaveBtn, "保存", "Save");
	RegLocale(tagPrevBtn, "上一页", "Prev");
	RegLocale(tagNextBtn, "下一页", "Next");
	frame.tagPrevBtn = tagPrevBtn;
	frame.tagNextBtn = tagNextBtn;
	frame.tagPageText = tagPageText;

	-- 语言/重逢音效两个选择器统一亮色文字（默认米黄在羊皮纸上偏暗，用户看不清）
	local function BrightenSelector(btn)
		btn.labelRest = IVORY;
		btn.labelHover = {1.0, 0.98, 0.92};
		btn.label:SetTextColor(unpack(IVORY));
	end
	BrightenSelector(soundSelBtn);
	BrightenSelector(langSelBtn);

	-- 列表行：点行选中进编辑器；删除两段确认（同名单：删除 → 确认红，鼠标移开复原）
	local selectedTag; -- 正在编辑的标签名（nil = 新建）
	local tagListPage = 1;
	local RefreshTagList;
	local function SelectTag(name)
		selectedTag = name;
		tagEditInput:SetText(name or "");
		if name then
			for _, ct in ipairs(db.customTags or {}) do
				if ct.name == name then
					SetTagColorHex(ct.hex);
				end
			end
		else
			SetTagColorHex("ffcc6a");
		end
		RefreshTagList();
	end
	RefreshTagList = function()
		for _, o in ipairs({ tagListChild:GetChildren() }) do
			o:Hide(); o:SetParent(nil);
		end
		-- 分页：每页 10 条、一行两列；行距随字号
		local all = db.customTags or {};
		local perPage = 10;
		local totalPages = math.max(1, math.ceil(#all / perPage));
		tagListPage = math.max(1, math.min(tagListPage, totalPages));
		-- 没有上/下一页时按钮调暗（文字和底都降透明度），点了也不会翻
		tagPrevBtn.label:SetAlpha(tagListPage > 1 and 1 or 0.35);
		tagPrevBtn.bg:SetAlpha(tagListPage > 1 and 1 or 0.45);
		tagNextBtn.label:SetAlpha(tagListPage < totalPages and 1 or 0.35);
		tagNextBtn.bg:SetAlpha(tagListPage < totalPages and 1 or 0.45);
		local k = db.fontSize / baseFontSize;
		local pitch = math.max(math.floor(20 * k + 0.5), 20);
		local rowH = pitch - 2;
		local colW = math.max(math.floor((settingsPanel:GetWidth() - 20 - 12) / 2 + 0.5), 120);
		tagListChild:SetWidth(2 * colW + 12);
		local first = (tagListPage - 1) * perPage;
		local last = math.min(first + perPage, #all);
		for i = first + 1, last do
			local ct = all[i];
			local slot = i - first - 1;
			local col = slot % 2; -- 0=左列 1=右列
			local rowi = math.floor(slot / 2); -- 0..4
			local row = CreateFrame("Button", nil, tagListChild);
			row:SetSize(colW, rowH);
			row:SetPoint("TOPLEFT", tagListChild, "TOPLEFT", col * (colW + 12), -rowi * pitch);
			if selectedTag == ct.name then
				Rounded(row, "BACKGROUND", BROWN, 0.18):SetAllPoints(true);
			end
			local dot = row:CreateTexture(nil, "OVERLAY");
			dot:SetSize(10, 10);
			dot:SetPoint("LEFT", row, "LEFT", 6, 0);
			dot:SetColorTexture(
				tonumber("0x" .. ct.hex:sub(1, 2)) / 255,
				tonumber("0x" .. ct.hex:sub(3, 4)) / 255,
				tonumber("0x" .. ct.hex:sub(5, 6)) / 255, 1);
			local txt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
			txt:SetPoint("LEFT", dot, "RIGHT", 8, 0);
			txt:SetText(ct.name);
			txt:SetTextColor(unpack(BROWN));
			SetListFont(txt); -- 标签列表跟随字号设置
			row:EnableMouse(true);
			row:RegisterForClicks("LeftButtonUp");
			row:SetScript("OnClick", function()
				SelectTag(ct.name);
			end);
			local delBtn = CreateFrame("Button", nil, row);
			delBtn:SetSize(DelWidth(), rowH);
			delBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0);
			delBtn:SetFrameLevel(row:GetFrameLevel() + 1);
			delBtn:EnableMouse(true);
			delBtn:RegisterForClicks("LeftButtonUp");
			local delText = delBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
			delText:SetPoint("CENTER");
			delText:SetText(T("删除", "Del"));
			delText:SetTextColor(unpack(BROWN_FAINT));
			SetListFont(delText);
			delBtn:SetFontString(delText);
			local delArm = Rounded(delBtn, "BACKGROUND", BRICK, 0.9);
			delArm:SetAllPoints(true);
			delArm:SetAlpha(0);
			local delArmed = false;
			delBtn:SetScript("OnEnter", function()
				delText:SetTextColor(unpack(BRICK));
			end);
			delBtn:SetScript("OnLeave", function()
				delText:SetTextColor(unpack(BROWN_FAINT));
				if delArmed then
					delArmed = false;
					delBtn:SetText(T("删除", "Del"));
					delArm:SetAlpha(0);
				end
			end);
			delBtn:SetScript("OnClick", function()
				if not delArmed then
					delArmed = true;
					delBtn:SetText(T("确认", "Sure?"));
					delArm:SetAlpha(0.9);
					return;
				end
				SmallWorld_RemoveCustomTag(ct.name);
				if selectedTag == ct.name then
					SelectTag(nil);
				else
					RefreshTagList();
				end
				SmallWorld_RefreshRows();
			end);
		end
		tagListChild:SetHeight(5 * pitch);
		-- 编辑行锚在列表块下方（块高随字号/行距变），其余控件 LEFT 链在色块上会跟着走
		tagEditSwatch:ClearAllPoints(); -- 必须先清旧锚：否则首次创建时的 -188 静态锚仍然生效，色块/输入框不动
		tagEditSwatch:SetPoint("TOPLEFT", tagMgrLabel, "BOTTOMLEFT", 0, -(28 + 5 * pitch + 10)); -- 跟随标题行，列表下方留 10px
		tagPageText:SetText(("%d/%d"):format(tagListPage, totalPages));
	end;
	frame.RefreshTagList = RefreshTagList;
	RefreshTagList();

	-- 保存：编辑中的名字+颜色写回（编辑器空选 = 新建）；保存后清空编辑器回到新建态
	tagSaveBtn:SetScript("OnClick", function()
		local newName = tagEditInput:GetText();
		if not newName or newName == "" then
			Msg("ffd100", "请先输入标签名。", "Type a tag name first.");
			return;
		end
		if selectedTag then
			SmallWorld_UpdateCustomTag(selectedTag, newName, tagColor);
		else
			if not SmallWorld_AddCustomTag(newName, tagColor) then
				Msg("ffd100", "已有同名标签。", "That tag name already exists.");
				return;
			end
			tagListPage = math.max(1, math.ceil(#(db.customTags or {}) / 10)); -- 新标签排在末尾，翻到它那页
		end
		SelectTag(nil); -- 清空文本框，回到新建态
		SmallWorld_RefreshRows();
	end);
	tagPrevBtn:SetScript("OnClick", function()
		if tagListPage > 1 then
			tagListPage = tagListPage - 1;
			RefreshTagList();
		end
	end);
	tagNextBtn:SetScript("OnClick", function()
		local totalPages = math.max(1, math.ceil(#(db.customTags or {}) / 10));
		if tagListPage < totalPages then
			tagListPage = tagListPage + 1;
			RefreshTagList();
		end
	end);

	-- 标题下的棕色细分隔线
	local line = frame:CreateTexture(nil, "OVERLAY");
	line:SetColorTexture(LIGHTBROWN[1], LIGHTBROWN[2], LIGHTBROWN[3], 0.45);
	line:SetHeight(1);
	line:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -44);
	line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -44);
	frame.sepLine = line;

	-- 输入框（略深的羊皮纸底 + 棕边，聚焦砖红）+ 添加按钮
	local inputWrap = CreateFrame("Frame", nil, frame);
	inputWrap:SetSize(frame:GetWidth() - 120, 28);
	inputWrap:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -56);

	Rounded(inputWrap, "BACKGROUND", INPUT_TINT, 1):SetAllPoints(true);
	local inputBorder = RoundedBorder(inputWrap, "BORDER", BROWN, 0.4);
	inputBorder:SetAllPoints(true);

	local placeholder = inputWrap:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	placeholder:SetPoint("LEFT", inputWrap, "LEFT", 8, 0);
	placeholder:SetTextColor(unpack(BROWN_FAINT));
	RegLocale(placeholder, "输入名字，回车录入", "Type a name, press Enter");
	RegText(placeholder, baseFontSize);

	local input = CreateFrame("EditBox", nil, inputWrap);
	input:SetSize(inputWrap:GetWidth() - 16, 24);
	input:SetPoint("LEFT", inputWrap, "LEFT", 8, 0);
	input:SetFontObject("GameFontHighlight");
	input:SetTextColor(BROWN[1], BROWN[2], BROWN[3]);
	input:SetAutoFocus(false);
	input:EnableMouse(true);
	RegText(input, baseFontSize);
	-- 点输入区域的任何位置都把键盘焦点交给输入框（否则打字进不去，录入会读到空文本）
	inputWrap:SetScript("OnMouseDown", function()
		input:SetFocus();
	end);
	frame.inputWrap = inputWrap;
	frame.inputBox = input;

	frame.placeholder = placeholder;
	local function UpdatePlaceholder()
		placeholder:SetShown(input:GetText() == "" and not frame.compact); -- 简洁模式：窄窗不放占位文字
	end
	input:SetScript("OnTextChanged", UpdatePlaceholder);
	frame.UpdatePlaceholder = UpdatePlaceholder; -- 简洁模式切换时由 ApplyCompact 调用
	input:SetScript("OnEscapePressed", function(self)
		self:ClearFocus();
	end);
	input:SetScript("OnEditFocusGained", function()
		inputBorder:SetVertexColor(BRICK[1], BRICK[2], BRICK[3], 0.8);
	end);
	input:SetScript("OnEditFocusLost", function()
		inputBorder:SetVertexColor(BROWN[1], BROWN[2], BROWN[3], 0.4);
	end);
	input:SetScript("OnEnterPressed", function(self)
		SmallWorld_AddName(self:GetText());
		self:SetText("");
		self:ClearFocus();
	end);

	local add = CreateStyledButton(frame, T("录入", "Add"), false, 60);
	add:SetPoint("LEFT", inputWrap, "RIGHT", 8, 0);
	add:SetScript("OnClick", function()
		SmallWorld_AddName(input:GetText());
		input:SetText("");
	end);
	RegButton(add, 60, 26);
	RegText(add.label, baseFontSize);
	RegLocale(add, "录入", "Add");
	frame.add = add;

	-- 加当前目标
	local addCur = CreateStyledButton(frame, T("加当前目标", "Add target"), false, 120);
	addCur:SetScript("OnClick", function()
		SmallWorld_AddCurrentTarget();
	end);
	RegButton(addCur, 120, 26);
	RegText(addCur.label, baseFontSize);

	RegButton(addCur, 120, 26);
	RegText(addCur.label, baseFontSize);
	RegLocale(addCur, "加当前目标", "Add target");
	frame.addCur = addCur;

	-- 视图页签：常显。"在附近"是安全按钮——点它 = 完整寻访一次（收尾统一由 FinishScan 切视图）；
	-- "全部"只是普通的显示切换
	local tabFound = CreateStyledButton(frame, T("附近", "Nearby"), false, 76, "SmallWorldFoundTab");
	tabFound:SetAttribute("type", "macro");
	tabFound:SetAttribute("macrotext", "");
	tabFound:RegisterForClicks("AnyUp");
	tabFound:SetScript("PreClick", function()
		OpenBatch();
	end);
	tabFound:SetScript("PostClick", function()
		frame.filter = "found";
		SmallWorld_RefreshSubTabs(); -- 视图切到在附近，子页签按实时集合重算
		SmallWorld_ApplyFilter();
		ScheduleFinish();
	end);
	local tabAll = CreateStyledButton(frame, T("全部", "All"), true, 56);
	tabAll:SetScript("OnClick", function()
		frame.filter = "all";
		frame.tagFilter = nil; -- 切"全部"时同时重置标签过滤
		SmallWorld_RefreshSubTabs();
		SmallWorld_ApplyFilter();
	end);
	frame.tabAll = tabAll;
	frame.tabFound = tabFound;
	RegButton(tabFound, 76, 26);
	RegText(tabFound.label, baseFontSize);
	RegButton(tabAll, 56, 26);
	RegText(tabAll.label, baseFontSize);
	RegLocale(tabFound, "附近", "Nearby");
	RegLocale(tabAll, "全部", "All");

	-- 标签过滤子页签行：动态生成（有标签才显示），行内点击过滤名单
	local subTabBar = CreateFrame("Frame", nil, frame);
	subTabBar:SetHeight(20);
	subTabBar:Hide();
	frame.subTabBar = subTabBar;

	-- 名录滚动列表（底部锚在寻访按钮上方，随窗口缩放）
	local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate");
	scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -130);
	scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -34, 56);
	local child = CreateFrame("Frame", nil, scroll);
	child:SetSize(272, 1);
	scroll:SetScrollChild(child);
	frame.scrollFrame = scroll;
	frame.rowsChild = child;

	-- "在附近"视图里一个人都没寻到时的说明
	local emptyText = child:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	emptyText:SetPoint("TOPLEFT", child, "TOPLEFT", 8, -6);
	emptyText:SetJustifyH("LEFT");
	emptyText:SetTextColor(unpack(BROWN_FAINT));
	RegLocale(emptyText, "附近没有名录中的人。", "No one on the list is nearby.");
	SetListFont(emptyText);
	emptyText:Hide();
	frame.emptyText = emptyText;

	-- 承载隐藏安全按钮的常驻隐形面板：不挂在主窗口下，关窗后照样能用
	local clickHolder = CreateFrame("Frame", "SmallWorldClickHolder", UIParent);
	clickHolder:SetSize(1, 1);
	clickHolder:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0);
	clickHolder:SetFrameStrata("BACKGROUND");
	frame.clickHolder = clickHolder;

	-- 扫描入口（不可见）：/sw bind 的按键绑定要点一个具名
	-- 按钮；窗口里的寻访入口是"在附近"页签，与它走同一条宏
	local scan = CreateFrame("Button", "SmallWorldScanButton", clickHolder, "SecureActionButtonTemplate");
	scan:SetSize(1, 1);
	scan:SetAttribute("type", "macro");
	scan:SetAttribute("macrotext", "");
	scan:RegisterForClicks("AnyUp");
	scan:SetScript("PreClick", function()
		OpenBatch();
	end);
	scan:SetScript("PostClick", ScheduleFinish);
	frame.scanBtn = scan;

	-- 备注编辑器：屏幕正中，左侧多行输入（令牌原文），右侧分组标签面板，底部保存/取消
	local editor = CreateFrame("Frame", "SmallWorldNoteEditor", UIParent);
	editor:SetSize(560, 336);
	editor:SetPoint("CENTER", UIParent, "CENTER", 0, 30);
	editor:SetFrameStrata("TOOLTIP"); -- 必须高于主窗口的 DIALOG 层级，否则整个编辑器被主窗口盖住
	editor:SetMovable(true);
	editor:EnableMouse(true);
	editor:RegisterForDrag("LeftButton");
	editor:SetScript("OnDragStart", editor.StartMoving);
	editor:SetScript("OnDragStop", editor.StopMovingOrSizing);
	Textured(editor, "BORDER", "Parchment.png", PSLICE):SetAllPoints(true);
	Textured(editor, "OVERLAY", "ParchmentBorder.png", PSLICE):SetAllPoints(true);
	editor:Hide();
	tinsert(UISpecialFrames, "SmallWorldNoteEditor");

	local editorTitle = editor:CreateFontString(nil, "OVERLAY", "SystemFont_Large");
	editorTitle:SetPoint("TOPLEFT", editor, "TOPLEFT", 20, -18);
	editorTitle:SetTextColor(unpack(BROWN));
	frame.editor = editor;
	frame.editorTitle = editorTitle;

	local editorClose = CreateFrame("Button", nil, editor);
	editorClose:SetSize(28, 28);
	editorClose:SetPoint("TOPRIGHT", editor, "TOPRIGHT", -10, -8);
	local editorCloseText = editorClose:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	editorCloseText:SetPoint("CENTER");
	editorCloseText:SetText("×");
	editorCloseText:SetTextColor(unpack(BROWN_FAINT));
	editorClose:SetScript("OnClick", function()
		editor:Hide();
	end);

	-- 备注输入区：Social Diary 同款写法——多行 EditBox 装 ScrollFrame 里，
	-- 点击滚动区任意位置即聚焦，自由打字和编辑
	local editScroll = CreateFrame("ScrollFrame", nil, editor);
	editScroll:SetSize(320, 226);
	editScroll:SetPoint("TOPLEFT", editor, "TOPLEFT", 18, -58);
	editScroll:EnableMouse(true);
	editScroll:EnableMouseWheel(true);
	editScroll:SetScript("OnMouseDown", function()
		edit:SetFocus();
	end);
	editScroll:SetScript("OnMouseWheel", function(self, delta)
		local range = self:GetVerticalScrollRange();
		self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - delta * 16)));
	end);
	local edit = CreateFrame("EditBox", nil, editScroll);
	edit:SetMultiLine(true);
	edit:SetAutoFocus(false);
	edit:SetFontObject(GameFontHighlight);
	edit:SetTextColor(0, 0, 0, 1); -- 纸底黑字
	edit:SetWidth(300);
	edit:SetHeight(220);
	edit:SetTextInsets(8, 8, 6, 6);
	edit:SetScript("OnEscapePressed", function(self)
		self:ClearFocus();
	end);
	editScroll:SetScrollChild(edit);
	frame.editorEdit = edit;

	-- 右侧标签面板：分组标题 + 带色点的标签按钮（点击把 【标签：快照】 插进光标处）
	local px, py = 356, -62;
	for _, g in ipairs(NOTE_TAGS) do
		local head = editor:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		head:SetPoint("TOPLEFT", editor, "TOPLEFT", px, py);
		head:SetTextColor(unpack(BROWN_DIM));
		head:SetText(T(g.group, g.groupEn));
		frame.localeTexts[#frame.localeTexts + 1] = { head, g.group, g.groupEn };
		py = py - 26;
		for _, it in ipairs(g.items) do
			local tb = CreateFrame("Button", nil, editor);
			tb:SetSize(184, 24);
			tb:SetPoint("TOPLEFT", editor, "TOPLEFT", px, py);
			local tbBg = Rounded(tb, "BACKGROUND", {0.050, 0.050, 0.070}, 0.70);
			tbBg:SetAllPoints(true);
			local dotRGB = {
				tonumber("0x" .. string.sub(it.hex, 1, 2)) / 255,
				tonumber("0x" .. string.sub(it.hex, 3, 4)) / 255,
				tonumber("0x" .. string.sub(it.hex, 5, 6)) / 255,
			};
			local dot = tb:CreateTexture(nil, "OVERLAY");
			dot:SetSize(8, 8);
			dot:SetPoint("LEFT", tb, "LEFT", 8, 0);
			dot:SetColorTexture(dotRGB[1], dotRGB[2], dotRGB[3], 1);
			local tbText = tb:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
			tbText:SetPoint("LEFT", dot, "RIGHT", 6, 0);
			tbText:SetText(T(it.label, it.labelEn));
			frame.localeTexts[#frame.localeTexts + 1] = { tbText, it.label, it.labelEn };
			tbText:SetTextColor(1, 0.96, 0.85);
			tb:SetScript("OnClick", function()
				if it.custom then
					SmallWorld_ToggleTimePicker();
					return;
				end
				local snap = NoteSnapshot(it);
				local piece;
				if it.key == "pos" or it.key == "time" or snap == it.label or snap == it.labelEn or snap == "" then
					piece = "【" .. snap .. "】";
				else
					piece = "【" .. T(it.label, it.labelEn) .. T("：", ": ") .. snap .. "】";
				end
				local text = edit:GetText() or "";
				local b = edit:GetCursorPosition() or 0;
				if b > #text then
					b = #text;
				end
				-- 紧挨另一个标签时补空格隔开，确保标签之间有可点击的间隙
				if b > 0 and text:sub(b, b) == "】" and piece:sub(1, 3) == "【" then
					piece = " " .. piece;
				end
				if b < #text and text:sub(b + 1, b + 3) == "【" and piece:sub(-3) == "】" then
					piece = piece .. " ";
				end
				edit:SetText(text:sub(1, b) .. piece .. text:sub(b + 1));
				edit:SetCursorPosition(b + #piece);
				edit:SetFocus();
			end);
			if it.custom then
				frame.timeCustomBtn = tb;
			end
			py = py - 28;
		end
		py = py - 10;
	end

	-- 自定义时间小面板：从"自定义时间"标签下方弹出，年月日时分微调后插入
	local tp = CreateFrame("Frame", nil, editor);
	tp:SetSize(200, 122);
	tp:SetPoint("TOPLEFT", editor, "TOPLEFT", 350, -142);
	tp:SetFrameLevel(editor:GetFrameLevel() + 10); -- 压在标签按钮之上
	local tpBg = tp:CreateTexture(nil, "ARTWORK");
	tpBg:SetColorTexture(0.050, 0.050, 0.070, 1);
	tpBg:SetAllPoints(true);
	RoundedBorder(tp, "OVERLAY", {0.850, 0.680, 0.330}, 0.90):SetAllPoints(true);
	tp:Hide();
	frame.timePopover = tp;

	local function TimeField(label, en, x, y, w)
		local cap = tp:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		cap:SetPoint("TOPLEFT", tp, "TOPLEFT", x, y);
		cap:SetTextColor(unpack(BROWN_FAINT));
		cap:SetText(T(label, en));
		frame.localeTexts[#frame.localeTexts + 1] = { cap, label, en };
		local box = CreateFrame("EditBox", nil, tp);
		box:SetSize(w, 18);
		box:SetPoint("TOPLEFT", tp, "TOPLEFT", x + 26, y - 2);
		Rounded(box, "BACKGROUND", INPUT_TINT, 1):SetAllPoints(true);
		box:SetFontObject(GameFontHighlight);
		box:SetAutoFocus(false);
		box:SetScript("OnEscapePressed", function(self)
			self:ClearFocus();
		end);
		return box;
	end
	tp.year = TimeField("年", "Y", 10, -10, 44);
	tp.month = TimeField("月", "M", 104, -10, 30);
	tp.day = TimeField("日", "D", 160, -10, 30);
	tp.hour = TimeField("时", "H", 10, -44, 30);
	tp.min = TimeField("分", "M", 104, -44, 30);

	local tpInsert = CreateFrame("Button", nil, tp);
	tpInsert:SetSize(64, 22);
	tpInsert:SetPoint("BOTTOMRIGHT", tp, "BOTTOMRIGHT", -8, 6);
	Rounded(tpInsert, "BACKGROUND", BRICK, 0.90):SetAllPoints(true);
	local tpInsertText = tpInsert:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	tpInsertText:SetPoint("CENTER");
	RegLocale(tpInsertText, "插入", "Insert");
	frame.timeInsertBtn = tpInsert;
	frame.timeY = tp.year;
	frame.timeM = tp.month;
	frame.timeD = tp.day;
	frame.timeH = tp.hour;
	frame.timeMin = tp.min;
	tpInsert:SetScript("OnClick", function()
		local function num(v, lo, hi, dflt)
			local x = tonumber(v);
			if not x then
				return dflt;
			end
			return math.max(lo, math.min(hi, x));
		end
		local stamp = string.format("%02d-%02d-%02d %02d:%02d",
			num(tp.year:GetText(), 0, 99, 26),
			num(tp.month:GetText(), 1, 12, 1),
			num(tp.day:GetText(), 1, 31, 1),
			num(tp.hour:GetText(), 0, 23, 0),
			num(tp.min:GetText(), 0, 59, 0));
		local text = edit:GetText() or "";
		local b = edit:GetCursorPosition() or 0;
		if b > #text then
			b = #text;
		end
		local piece = "【" .. stamp .. "】";
		if b > 0 and text:sub(b, b) == "】" then
			piece = " " .. piece;
		end
		if b < #text and text:sub(b + 1, b + 3) == "【" then
			piece = piece .. " ";
		end
		edit:SetText(text:sub(1, b) .. piece .. text:sub(b + 1));
		edit:SetCursorPosition(b + #piece);
		tp:Hide();
		edit:SetFocus();
	end);
	local tpCancel = CreateFrame("Button", nil, tp);
	tpCancel:SetSize(52, 22);
	tpCancel:SetPoint("BOTTOMLEFT", tp, "BOTTOMLEFT", 8, 6);
	Rounded(tpCancel, "BACKGROUND", {0.300, 0.230, 0.150}, 0.90):SetAllPoints(true);
	local tpCancelText = tpCancel:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	tpCancelText:SetPoint("CENTER");
	RegLocale(tpCancelText, "取消", "Cancel");
	tpCancel:SetScript("OnClick", function()
		tp:Hide();
	end);

	-- 底部：保存 / 取消
	local editorSave = CreateStyledButton(editor, T("保存", "Save"), true, 84);
	editorSave:SetPoint("BOTTOMRIGHT", editor, "BOTTOMRIGHT", -16, 14);
	editorSave:SetScript("OnClick", function()
		local t = strtrim(NoteDisplayToToken(frame.editorEdit:GetText() or ""));
		if t ~= "" then
			db.notes[frame.editorName] = t;
		else
			db.notes[frame.editorName] = nil;
		end
		editor:Hide();
		SmallWorld_RefreshRows();
	end);
	local editorCancel = CreateStyledButton(editor, T("取消", "Cancel"), false, 84);
	editorCancel:SetPoint("RIGHT", editorSave, "LEFT", -8, 0);
	editorCancel:SetScript("OnClick", function()
		editor:Hide();
	end);
	RegLocale(editorSave, "保存", "Save");
	RegLocale(editorCancel, "取消", "Cancel");
	frame.editorSave = editorSave;
	frame.editorCancel = editorCancel;

	-- 右下角缩放把手：按住拖动即可调整窗口大小
	local grip = CreateFrame("Button", nil, frame);
	grip:SetSize(20, 20);
	grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0);
	grip:EnableMouse(true);
	local gripTex = Textured(grip, "BACKGROUND", "Grip.png");
	gripTex:SetAllPoints(grip);
	grip:SetScript("OnMouseDown", function()
		frame:StartSizing("BOTTOMRIGHT");
	end);
	grip:SetScript("OnMouseUp", function()
		frame:StopMovingOrSizing();
		SavePosition();
	end);

	-- 尺寸变化和字号变化共用一套布局
	frame:SetScript("OnSizeChanged", function()
		LayoutPanel();
	end);

	-- 宽横幅提示已按需求移除：重逢 = 音效（可选"无"）+ 胶囊数字 + 聊天行，足够

	-- 胶囊：附近故人数量的实时小指示器；点一下展开主窗口，可拖动、位置记忆
	local pill = CreateFrame("Button", "SmallWorldPill", UIParent, "InsecureActionButtonTemplate");
	pill:SetSize(72, 22);
	if db.pillUi then
		pill:SetPoint(db.pillUi.point, UIParent, db.pillUi.relPoint, db.pillUi.x, db.pillUi.y);
	elseif TargetFrame then
		pill:SetPoint("TOPLEFT", TargetFrame, "TOPRIGHT", 14, -74); -- 横幅出现位置的下方
	else
		pill:SetPoint("TOP", UIParent, "TOP", 0, -120);
	end
	pill:SetFrameStrata("MEDIUM"); -- 让位：所有菜单/弹窗/主窗口（DIALOG 及以上）都在胶囊之上，胶囊只盖住世界画面
	pill:SetMovable(true);
	pill:RegisterForDrag("LeftButton");
	pill:RegisterForClicks("LeftButtonUp");
	pill:SetAttribute("useOnKeyDown", false);
	pill:SetScript("OnDragStart", function(h)
		h.dragging = true;
		h:StartMoving();
	end);
	pill:SetScript("OnDragStop", function(h)
		h:StopMovingOrSizing();
		h.dragging = false;
		local point, _, relPoint, x, y = h:GetPoint(1);
		db.pillUi = { point = point, relPoint = relPoint, x = x, y = y };
	end);
	pill:SetScript("OnClick", function()
		if pill.dragging then
			return;
		end
		frame.filter = "found";
		SmallWorld_RefreshSubTabs(); -- 开窗切到"在附近"，子页签必须按实时集合重算，不能残留全部视图的标签
		SmallWorld_ApplyFilter();
		frame:Show();
	end);
	local pillBg = Rounded(pill, "BACKGROUND", {0.050, 0.050, 0.070}, 0.85);
	pillBg:SetAllPoints(true);
	local pillBorder = RoundedBorder(pill, "OVERLAY", {0.850, 0.680, 0.330}, 0.90);
	pillBorder:SetAllPoints(true);
	local pillText = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	pillText:SetPoint("CENTER");
	pillText:SetText(T("故人 0", "Faces 0"));
	frame.pill = pill;
	frame.pillText = pillText;
	frame.plateNames = {};
	frame.nearby = {}; -- 进入/离开事件维护的实时集合（upperName -> 显示名）
	frame.diag = diag; -- 诊断计数的引用（/sw debug 直接读文件级 local，挂一份只为自动化测试能读到）

	ApplyPanelScale();
	LayoutPanel();
	SmallWorld_RefreshRows();
	SmallWorld_ApplyCompact();
	SmallWorld_UpdatePill();

	-- 切语言（设置页「语言」行触发）：按 db.locale 重定语言，重设全部登记文案，
	-- 再让行/计数/胶囊这些动态文字按新语言重建。安全：都不碰保护属性
	frame.ApplyLocale = function()
		EvalLang();
		SMALLWORLD_HEADER = AppTitle();
		for _, item in ipairs(frame.localeTexts) do
			item[1]:SetText(T(item[2], item[3]));
		end
		frame.compactBtn:SetText(CompactLabel());
		frame.soundSelBtn:SetText(db.soundKey == "NONE" and T("无", "None") or (db.soundKey or "RAID_WARNING"));
		if frame.editorName and frame.editor:IsShown() then
			frame.editorTitle:SetText(T("备注：%s", "Note: %s"):format(frame.editorName));
		end
		langSelBtn:SetText(LangModeLabel(CurrentLangMode()));
		SmallWorld_RefreshRows(); -- 行占位（标签/备注/删除）按新语言重建，连带子页签与计数
		SmallWorld_UpdatePill();
	end
end

-- 整页布局：纵向从上到下 = 标题区 / 输入行（输入框+录入+加当前目标） / 页签行 /
-- 名单滚动区 / 扫描按钮。所有间距、位置按字号比例 k 推出来，窗口拖多大就铺多大
LayoutPanel = function()
	if not frame or not frame.title or InCombatLockdown() then
		return;
	end
	local k = db.fontSize / baseFontSize;
	local pad = math.floor(16 * k + 0.5);
	local gap = math.floor(8 * k + 0.5);
	local titleH = math.floor((select(2, SystemFont_Large:GetFont())) * k + 0.5);
	local rowH = RowHeight();
	local inputH = rowH + 2;
	local topH = pad + titleH + math.floor(6 * k + 0.5);
	local tabsY = topH + inputH + gap + math.floor(10 * k + 0.5); -- 输入区和名单区之间的空带
	local bottomPad = math.floor(26 * k + 0.5); -- 羊皮纸边框装饰约占 15px，留够才不压边
	local w = frame:GetWidth();

	-- 内容列起点：给左侧菜单栏让出一条竖带（简洁模式菜单栏隐藏，内容直接贴左，名单更宽）
	local contentX = pad + (frame.compact and 0 or math.floor(56 * k + 0.5));

	-- 左侧菜单栏：标题行以下贴左缘整列
	frame.menuBar:ClearAllPoints();
	frame.menuBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(topH + 2));
	frame.menuBar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, bottomPad);
	frame.menuBar:SetWidth(math.floor(56 * k + 0.5));

	-- 菜单按钮：按各自实际高度动态排 y（按钮随字号缩放，写死坐标会挤在一起）
	local menuPad = math.floor(12 * k + 0.5);
	local menuGap = math.floor(14 * k + 0.5);
	frame.btnList:ClearAllPoints();
	frame.btnList:SetPoint("TOPLEFT", frame.menuBar, "TOPLEFT", math.floor(5 * k + 0.5), -menuPad);
	frame.btnSettings:ClearAllPoints();
	frame.btnSettings:SetPoint("TOPLEFT", frame.menuBar, "TOPLEFT", math.floor(5 * k + 0.5), -(menuPad + frame.btnList:GetHeight() + menuGap));

	-- 标题区：标题独占左侧，右上角只有 ×
	frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", pad, -pad);
	frame.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -pad, -pad);
	frame.sepLine:SetPoint("TOPLEFT", frame, "TOPLEFT", contentX, -topH);
	frame.sepLine:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -pad, -topH);

	-- 输入行：输入框 + 录入 + 加当前目标
	frame.inputWrap:SetPoint("TOPLEFT", frame, "TOPLEFT", contentX, -(topH + gap));
	frame.inputWrap:SetHeight(inputH);
	frame.inputWrap:SetWidth(math.max(w - contentX - pad - math.floor(196 * k + 0.5), 80));
	frame.inputBox:SetWidth(math.max(frame.inputWrap:GetWidth() - 2 * math.floor(8 * k + 0.5), 60));
	frame.add:SetPoint("LEFT", frame.inputWrap, "RIGHT", gap, 0);
	frame.addCur:SetPoint("LEFT", frame.add, "RIGHT", gap, 0);

	-- 页签行：左侧页签
	frame.tabFound:SetPoint("TOPLEFT", frame, "TOPLEFT", contentX, -(tabsY));
	frame.tabAll:SetPoint("LEFT", frame.tabFound, "RIGHT", gap, 0);

	-- 标签子页签行：锚在页签行下；显示时名单区整体下移一行
	local subH = 0;
	if frame.subTabBar and frame.subTabBar:IsShown() then
		subH = math.floor(22 * k + 0.5);
		frame.subTabBar:ClearAllPoints();
		frame.subTabBar:SetPoint("TOPLEFT", frame, "TOPLEFT", contentX, -(tabsY + rowH));
		frame.subTabBar:SetWidth(w - contentX - pad);
		frame.subTabBar:SetHeight(subH);
	end

	-- 名单滚动区（底部直接留白：扫描按钮已移除，"在附近"页签即是寻访）
	local scrollY = tabsY + rowH + gap + (subH > 0 and (subH + gap) or 0);
	local scrollRight = pad + math.floor(26 * k + 0.5); -- 滚动区右缘到窗口右缘（含滚动条让位）
	frame.scrollFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", contentX, -scrollY);
	frame.scrollFrame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -scrollRight, bottomPad + rowH + gap);

	-- 设置面板与内容列对齐（和名单互斥显示）
	if frame.settingsPanel then
		frame.settingsPanel:ClearAllPoints();
		frame.settingsPanel:SetPoint("TOPLEFT", frame, "TOPLEFT", contentX, -(topH + gap));
		frame.settingsPanel:SetWidth(math.max(w - contentX - pad, 100));
		frame.settingsPanel:SetHeight(math.floor(270 * k + 0.5)); -- 高度也随字号，标签列表/编辑器/音效行按比例排
	end

	-- 底部固定区：收起在右（简洁按钮在它右边）、人数挂在收起左侧。注意底边锚点的 y 正数
	-- 才是向上（窗口内），负数会跑到羊皮纸外面；建在别处的元素重锚前必须先清旧锚，否则成环被拒
	frame.compactBtn:ClearAllPoints();
	frame.compactBtn:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -pad, bottomPad);
	frame.collapse:ClearAllPoints();
	frame.collapse:SetPoint("RIGHT", frame.compactBtn, "LEFT", -gap, 0);
	frame.countText:ClearAllPoints();
	frame.countText:SetPoint("RIGHT", frame.collapse, "LEFT", -gap, 0);
	frame.countText:SetWidth(math.floor(90 * k + 0.5));

	-- 名单行宽 = 滚动视口宽再让出滚动条：行必须完整落在视口里，否则右缘被裁掉
	-- （"删除"只显示半个字就是这个原因——之前行宽按窗口算，比视口宽出一截）
	local rowW = math.max(w - contentX - scrollRight - math.floor(18 * k + 0.5), 120);
	frame.rowsChild:SetWidth(rowW);
	for _, row in ipairs(rows) do
		row:SetWidth(rowW);
		if row.label then
			row.label:SetWidth(LabelWidth(rowW));
		end
	end
end


------------------------------------------------------------------------
-- 小地图按钮：左键开关名录，拖动绕小地图移动，位置记忆
------------------------------------------------------------------------

-- 与其他插件一致：按钮 30x30，中心压在小地图圆环上（半径 = 地图宽的一半 + 10）
local function MinimapRadius()
	return ((Minimap and Minimap.GetWidth and Minimap:GetWidth() or 140) / 2) + 10;
end

local function PlaceMinimapButton(btn, angle)
	btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * MinimapRadius(), math.sin(angle) * MinimapRadius());
end

local function CreateMinimapButton()
	if frame.minimapBtn then
		return;
	end

	local btn = CreateFrame("Button", "SmallWorldMinimapButton", Minimap);
	btn:SetFrameStrata("MEDIUM");
	btn:SetFrameLevel(8);
	btn:SetSize(30, 30);
	btn:EnableMouse(true);

	local bgTex = btn:CreateTexture(nil, "BACKGROUND");
	bgTex:SetTexture("Interface/Minimap/UI-Minimap-Background");
	bgTex:SetVertexColor(0.88, 0.81, 0.66);
	bgTex:SetAllPoints(btn);

	local ring = Textured(btn, "BORDER", "MinimapRing.png");
	ring:SetAllPoints(btn);

	local glyph = btn:CreateFontString(nil, "OVERLAY", "SystemFont_Large");
	glyph:SetPoint("CENTER", btn, "CENTER", 0, -1);
	glyph:SetTextColor(BROWN[1], BROWN[2], BROWN[3]);
	glyph:SetText(T("录", "S"));
	if frame.localeTexts then
		frame.localeTexts[#frame.localeTexts + 1] = { glyph, "录", "S" }; -- 小地图按钮建在 CreateUI 之后，直接补登记
	end

	local dragged = false;
	btn:RegisterForDrag("LeftButton");
	btn:RegisterForClicks("LeftButtonUp");
	btn:SetScript("OnDragStart", function(self)
		dragged = true;
		self:SetScript("OnUpdate", function(self)
			local mx, my = Minimap:GetCenter();
			local px, py = GetCursorPosition();
			local scale = UIParent:GetEffectiveScale();
			local angle = math.atan2(py / scale - my, px / scale - mx);
			db.minimapAngle = angle;
			PlaceMinimapButton(self, angle);
		end);
	end);
	btn:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil);
	end);
	btn:SetScript("OnClick", function(self)
		if dragged then
			dragged = false; -- 拖完松手的那一下不当作点击
			return;
		end
		SmallWorld_Toggle();
	end);
	btn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT");
		GameTooltip:SetText(AppTitle());
		GameTooltip:AddLine(T("左键：打开 / 关闭名录", "Left-click: open or close"));
		GameTooltip:AddLine(T("拖动：绕小地图移动", "Drag: move around the minimap"));
		GameTooltip:Show();
	end);
	btn:SetScript("OnLeave", function()
		GameTooltip:Hide();
	end);

	frame.minimapBtn = btn;
	PlaceMinimapButton(btn, db.minimapAngle or math.rad(215));
end

function SmallWorld_Toggle()
	if not frame then
		return;
	end
	if frame:IsShown() then
		frame:Hide(); -- OnHide 钩子会保存位置
	else
		-- 打开默认"在附近"：列表由姓名板进出事件实时维护，无需扫描；
		-- 「在附近」页签的完整寻访可让目标停在故人身上
		frame.filter = "found";
		SmallWorld_RefreshSubTabs(); -- 开窗切到"在附近"，子页签必须按实时集合重算，不能残留全部视图的标签
		SmallWorld_ApplyFilter();
		frame:Show();
	end
end

-- 自定义时间小面板的开关：打开时预填当前时间
function SmallWorld_ToggleTimePicker()
	local tp = frame and frame.timePopover;
	if not tp then
		return;
	end
	if tp:IsShown() then
		tp:Hide();
		return;
	end
	local stamp = (date and date("%Y-%m-%d %H:%M")) or "";
	tp.year:SetText(stamp:match("^%d%d(%d%d)") or ""); -- 只显示后两位
	tp.month:SetText(stamp:match("%-(%d%d)%-") or "");
	tp.day:SetText(stamp:match("%-(%d%d)%s") or "");
	tp.hour:SetText(stamp:match("%s(%d%d):") or "");
	tp.min:SetText(stamp:match(":(%d%d)$") or "");
	tp:Show();
end

-- 打开某位故人的备注编辑器
-- 添加自定义标签
function SmallWorld_AddCustomTag(name, hex)
	if not name or name == "" then return false end
	for _, ct in ipairs(db.customTags) do
		if ct.name == name then return false end
	end
	db.customTags[#db.customTags + 1] = { name = name, hex = hex or "ffcc6a" };
	return true
end

-- 删除自定义标签（同步清除故人绑定）
function SmallWorld_RemoveCustomTag(tagName)
	for i = #db.customTags, 1, -1 do
		if db.customTags[i].name == tagName then
			table.remove(db.customTags, i);
		end
	end
	for name, tag in pairs(db.nameTags) do
		if tag == tagName then
			db.nameTags[name] = nil;
		end
	end
end

-- 修改标签颜色
function SmallWorld_SetTagColor(tagName, hex)
	for _, ct in ipairs(db.customTags) do
		if ct.name == tagName then
			ct.hex = hex;
			return;
		end
	end
end

-- 改名/改色（改名时同步故人身上的绑定）
function SmallWorld_UpdateCustomTag(oldName, newName, hex)
	for _, ct in ipairs(db.customTags) do
		if ct.name == oldName then
			if newName and newName ~= "" and newName ~= oldName then
				ct.name = newName;
				for n, t in pairs(db.nameTags) do
					if t == oldName then
						db.nameTags[n] = newName;
					end
				end
			end
			if hex then
				ct.hex = hex;
			end
			return true;
		end
	end
	return false;
end

-- 给故人设置标签
function SmallWorld_SetRowTagNamed(name, tagName)
	db.nameTags = db.nameTags or {};
	db.nameTags[name] = tagName;
end

-- 简洁模式的显隐：加当前目标在窄窗里放不下，暂隐（设置页本来就隐藏）
-- 简洁模式同时隐藏左侧菜单栏：空间全给名单，页面锁在「名单」，点「详细」恢复菜单
function SmallWorld_ApplyCompact()
	if frame and frame.compact and frame.tagFilter then
		frame.tagFilter = nil; -- 标签页签在简洁下不显示，别留看不见的过滤条件
		SmallWorld_ApplyFilter();
	end
	if frame and frame.menuBar then
		frame.menuBar:SetShown(not frame.compact);
	end
	if frame and frame.addCur then
		frame.addCur:SetShown(frame.activePage ~= "settings" and not frame.compact);
	end
	if frame and frame.UpdatePlaceholder then
		frame.UpdatePlaceholder(); -- 简洁模式：输入框不放占位文字
	end
end

-- 页签切换：名单 / 设置
function SmallWorld_SwitchPage()
	if not frame or not frame.settingsPanel then return end
	if frame.compact then
		return; -- 简洁模式锁定名单页：侧菜单已隐藏，点「详细」退出简洁后再换页
	end
	local isSettings = frame.activePage == "settings";
	-- 名单内容控件
	if frame.inputWrap then frame.inputWrap:SetShown(not isSettings); end
	if frame.add then frame.add:SetShown(not isSettings); end
	if frame.addCur then frame.addCur:SetShown(not isSettings and not frame.compact); end
	if frame.tabAll then frame.tabAll:SetShown(not isSettings); end
	if frame.tabFound then frame.tabFound:SetShown(not isSettings); end
	if frame.scrollFrame then frame.scrollFrame:SetShown(not isSettings); end
	if frame.countText then frame.countText:SetShown(not isSettings); end
	if frame.collapse then frame.collapse:SetShown(not isSettings); end
	if frame.compactBtn then frame.compactBtn:SetShown(not isSettings); end -- 简洁开关只在「名单」页
	if frame.sepLine then frame.sepLine:SetShown(not isSettings); end
	-- 设置面板
	if frame.settingsPanel then frame.settingsPanel:SetShown(isSettings); end
	if frame.tagListChild then frame.tagListChild:SetShown(isSettings); end
	-- 菜单按钮选中态（样式按钮：选中用主色底，未选中用普通底）
	SetButtonPrimary(frame.btnList, not isSettings);
	SetButtonPrimary(frame.btnSettings, isSettings);
	SmallWorld_RefreshSubTabs();
	LayoutPanel();
end

function SmallWorld_OpenNoteEditor(name)
	if not frame or not frame.editorEdit then
		return;
	end
	frame.editorName = name;
	frame.editorTitle:SetText(T("备注：%s", "Note: %s"):format(name));
	frame.editorEdit:SetText(NoteTokenToDisplay(db.notes and db.notes[name] or ""));
	frame.editor:Show();
	frame.editorEdit:SetFocus();
end

------------------------------------------------------------------------
-- 事件：初始化 + 目标变化时查名录
------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame");
	eventFrame:RegisterEvent("ADDON_LOADED");
	eventFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED");
eventFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED");
eventFrame:RegisterEvent("UPDATE_MOUSEOVER_UNIT");
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED");
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD");
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA");
eventFrame:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
		-- 存档迁移：tlist 时代的存档键原样收编（同一张表换个键名，数据零丢失）。
		-- 旧键名必须保持字面量（_G. 前缀），不能被任何全局重命名误伤
		if not SmallWorldDB and _G.TargetListDB then
			SmallWorldDB = _G.TargetListDB;
		end
		_G.TargetListDB = nil;
		SmallWorldDB = SmallWorldDB or { names = {} };
		db = SmallWorldDB;
		db.notes = db.notes or {};
		db.customTags = db.customTags or {};
		db.nameTags = db.nameTags or {};
		baseFontSize = BaseFontSize();
		db.fontSize = db.fontSize or baseFontSize;
		RebuildLookup();

		-- 认人靠姓名板：友方姓名板客户端默认关闭，打开它（关掉就找不到附近的人）
		if GetCVar and SetCVar and tonumber(GetCVar("nameplateShowFriends") or "0") ~= 1 then
			SetCVar("nameplateShowFriends", "1");
			Msg("7f7f7f", "已开启友方姓名板——认人靠它；关掉后“在附近”会失效。", "Friendly nameplates enabled — spotting relies on them; Nearby breaks if you turn them off.");
		end

		-- 初始化出错时把错误直接打到聊天栏，方便定位（不吞错误）
		local ok, err = xpcall(CreateUI, function(e)
			return tostring(e) .. "  " .. T("位置：", "at: ") .. debugstack(2, 1, 0);
		end);
		if ok then
			CreateMinimapButton();
			RefreshScanSecure();
			-- 定期对账"在附近"：REMOVED 缺席/友方姓名板被关时，名单也能如实减员
			if C_Timer and C_Timer.NewTicker then
				C_Timer.NewTicker(2, ReconcileNearby);
			end
			Msg("7fff7f", "已开启。/smallworld 或小地图按钮打开名录；/sw bind 键名 绑定快捷键。", "Small World is on. /smallworld or the minimap button opens the list; /sw bind <key> to bind a hotkey.");
		else
			Msg("ff2020", "界面初始化出错：%s", "UI init failed: %s", err);
		end
	elseif event == "NAME_PLATE_UNIT_ADDED" then
		-- 进入：查名单 → 记"令牌 -> 名字"映射 → 进"在附近"
		if db and frame and frame.plateNames and arg1 then
			diag.added = diag.added + 1;
			local first, second, why = ReadPlayerName(arg1);
			local name = MatchListedName(first, second);
			-- 诊断行（仅 /sw debug 之后 60 秒内）：只打印玩家和读不到的，非玩家不逐条打印——
			-- 副本里满屏都是怪，逐条打就是刷屏。读不到的只报原因，秘密值本身不碰
			if frame.debugUntil and GetTime() < frame.debugUntil and why ~= "nonplayer" then
				local text = first and JoinName(first, second) or T("读不到(%s)", "unreadable(%s)"):format(why);
				MsgDiag("姓名板 %s 出现：名字=%s 匹配=%s", "Plate %s shown: name=%s match=%s",
					tostring(arg1), text, tostring(name));
			end
			-- 玩家且名字可读才记入令牌表：在名单里记匹配名，不在的记全名。
			-- 录入补扫靠这张表核对"谁此刻在场"
			if first then
				local prev = frame.plateNames[arg1];
				if prev and strupper(prev) ~= strupper(name or prev) and frame.nearby then
					frame.nearby[strupper(prev)] = nil; -- 令牌被新单位复用：旧名字离场
				end
				frame.plateNames[arg1] = name or JoinName(first, second);
				if name then
					SmallWorld_NoteNearby(name, arg1);
				end
			end
		end
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		-- 悬停：仅诊断模式下读一次名字并打印匹配结果（正常模式不读、不产生任何提示）；非玩家不打印
		if db and frame and frame.debugUntil and GetTime() < frame.debugUntil then
			local first, second, why = ReadPlayerName("mouseover");
			if why ~= "nonplayer" then
				local name = MatchListedName(first, second);
				local text = first and JoinName(first, second) or T("读不到(%s)", "unreadable(%s)"):format(why);
				MsgDiag("悬停：名字=%s 匹配=%s", "Hover: name=%s match=%s", text, tostring(name));
			end
		end
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		if frame and frame.plateNames and arg1 and frame.plateNames[arg1] then
			local name = frame.plateNames[arg1];
			frame.plateNames[arg1] = nil;
			local still = false;
			for _, n in pairs(frame.plateNames) do
				if strupper(n) == strupper(name) then
					still = true;
					break;
				end
			end
			if not still and frame.nearby then
				frame.nearby[strupper(name)] = nil; -- 离开视野：静默减员
				SmallWorld_RefreshSubTabs(); -- 在附近集合变了，子页签跟着当前视图重算
			end
			SmallWorld_UpdatePill();
			if frame:IsShown() and frame.filter == "found" then
				SmallWorld_ApplyFilter();
			end
		end
	elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
		-- 进世界/换区：屏幕尺寸这时才算得准，重新校准窗口宽度上限
		if frame and frame.SetResizeBounds and GetScreenWidth then
			frame.maxWindowWidth = math.floor(GetScreenWidth() * 0.8 + 0.5);
			frame:SetResizeBounds(320, 420, frame.maxWindowWidth, 820);
		end
		-- 换区域/过加载屏 = 旧的"附近"作废（短途跑动靠定期对账兜底，跨区必清）
		if frame and frame.nearby and next(frame.nearby) ~= nil then
			wipe(frame.nearby);
			if frame.plateNames then
				wipe(frame.plateNames);
			end
			SmallWorld_UpdatePill();
			SmallWorld_RefreshSubTabs();
			if frame:IsShown() and frame.filter == "found" then
				SmallWorld_ApplyFilter();
			end
		end
	elseif event == "PLAYER_REGEN_ENABLED" then
		if frame then
			if frame.panelDirty then
				frame.panelDirty = false;
				ApplyPanelScale();
				LayoutPanel();
			end
			if frame.rowsDirty then
				SmallWorld_RefreshRows();
			end
			if frame.scanDirty then
				RefreshScanSecure();
			end
		end
	end
end);

------------------------------------------------------------------------
-- 命令与按键绑定
------------------------------------------------------------------------

SLASH_SMALLWORLD1 = "/smallworld";
SLASH_SMALLWORLD2 = "/sw";
SlashCmdList["SMALLWORLD"] = function(msg)
	msg = strtrim(msg or "");
	local cmd, rest = msg:match("^(%S*)%s*(.-)$");
	cmd = strlower(cmd or "");
	if cmd == "add" and rest ~= "" then
		SmallWorld_AddName(rest);
	elseif cmd == "scan" then
		SmallWorld_Scan();
	elseif cmd == "debug" then
		-- 排错日志：一条命令把寻访链路的现状打全，截图即可定位。全部只读，不改任何状态。
		-- 统计要排在"姓名板快照"前面打印：快照本身会调 ReadPlayerName，会改动统计
		local version = "?";
		if GetAddOnMetadata then
			local okV, v = pcall(GetAddOnMetadata, ADDON_NAME, "Version");
			if okV and type(v) == "string" then
				version = v;
			end
		end
		local okZ, _, kind = pcall(IsInInstance);
		local place = okZ and T("副本类型 %s", "instance type %s"):format(tostring(kind or "none")) or T("副本类型未知", "instance type unknown");
		Msg("ffd100", "版本 %s；位置：%s（%s，none = 野外）", "Version %s; zone: %s (%s, none = outdoors)",
			version, (GetMinimapZoneText and GetMinimapZoneText()) or "?", place);
		if GetScreenWidth then
			Msg("ffd100", "屏幕=%dx%d 窗口宽度上限=%d（80%%）", "Screen=%dx%d, max window width=%d (80%%)", GetScreenWidth(), GetScreenHeight and GetScreenHeight() or 0, frame and frame.maxWindowWidth or 0);
		end
		local nearbyCount = 0;
		for _ in pairs((frame and frame.nearby) or {}) do
			nearbyCount = nearbyCount + 1;
		end
		Msg("ffd100", "名录 %d 人；附近 %d 人", "%d on the list; %d nearby", db and #db.names or 0, nearbyCount);
		Msg("ffd100", "本次在线统计：姓名板出现 %d 次——非玩家 %d、名字读不到（秘密值）%d、没有名字 %d",
			"This session: plates shown %d - non-players %d, unreadable (secret) names %d, no name %d",
			diag.added, diag.nonplayer, diag.secret, diag.empty);
		-- 姓名板快照：只读玩家那几块的名字（怪的名字是秘密值，不碰）；明细最多列 8 块
		local total, noToken, players, readable, lines = 0, 0, 0, 0, {};
		if C_NamePlate and C_NamePlate.GetNamePlates then
			for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
				total = total + 1;
				local unit = plate.namePlateUnitToken;
				if not (type(unit) == "string" and unit ~= "") then
					noToken = noToken + 1;
				elseif UnitIsPlayer and UnitIsPlayer(unit) then
					players = players + 1;
					local first, second, why = ReadPlayerName(unit);
					if first then
						readable = readable + 1;
						if #lines < 8 then
							lines[#lines + 1] = unit .. " " .. JoinName(first, second) .. (MatchListedName(first, second) and T("〔名录内〕", " [listed]") or "");
						end
					elseif #lines < 8 then
						lines[#lines + 1] = unit .. T(" 读不到(", " unreadable(") .. why .. ")";
					end
				end
			end
		end
		Msg("ffd100", "姓名板 %d 块：玩家 %d（名字可读 %d）、无令牌 %d，其余是非玩家", "Nameplates %d: players %d (readable %d), no token %d, the rest are non-players",
			total, players, readable, noToken);
		for _, line in ipairs(lines) do
			Msg("ffd100", "　%s", "  %s", line);
		end
		Msg("ffd100", "接口 issecretvalue：%s；友方姓名板开关 nameplateShowFriends=%s（应为 1，不是 1 则友方单位没有姓名板）",
			"API issecretvalue: %s; nameplateShowFriends=%s (should be 1; friendly units get no plates otherwise)",
			type(issecretvalue) == "function" and T("存在", "present") or T("不存在", "missing"),
			tostring(GetCVar and GetCVar("nameplateShowFriends")));
		local parts = {};
		for _, cv in ipairs({ "nameplateMaxRange", "nameplateMaxDistance", "nameplateRange", "nameplateOtherTopInset" }) do
			local ok, v = pcall(GetCVar, cv);
			parts[#parts + 1] = cv .. "=" .. (ok and tostring(v) or T("不存在", "missing"));
		end
		Msg("ffd100", "姓名板参数：%s", "Nameplate cvars: %s", table.concat(parts, "  "));
		frame.debugUntil = (GetTime and GetTime() or 0) + 60; -- 接下来 60 秒，玩家姓名板出现/悬停时打印诊断行
		Msg("ffd100", "诊断模式 60 秒：现在走到目标附近让它出现在屏幕上，看聊天栏的诊断行。", "Diagnostics on for 60s: walk near a target so its plate shows up, then read the chat lines.");
	elseif cmd == "test" then
		-- 诊断：让"在附近"页签改去 /click 一个只会"说话"的测试按钮，判定 /click 串接通道是否可用
		if frame and frame.tabFound and not InCombatLockdown() then
			EnsureClickButton(TEST_BUTTON):SetAttribute("macrotext", "/say " .. T("江湖录通道测试", "Small World channel test"));
			frame.tabFound:SetAttribute("macrotext", "/click " .. TEST_BUTTON);
			frame.scanChunksTestMode = true;
			Msg("ffd100", "测试就绪：现在点窗口里的「在附近」页签——角色喊出“Small World channel test”= 串接通道可用；没喊 = /click 被拦截。测完 /reload 恢复。", "Test ready: click the Nearby tab — if your character yells the test line, /click chaining works; if not, /click is blocked. /reload afterwards to restore.");
		else
			Msg("ffd100", "界面未就绪或正在战斗中，脱战后重试 /sw test。", "UI not ready or in combat — retry /sw test after combat.");
		end
	elseif cmd == "bind" and rest ~= "" then
		local key = strupper(rest);
		if _G["SmallWorldScanButton"] and SetBindingClick(key, "SmallWorldScanButton", "LeftButton") then
			SaveBindings(GetCurrentBindingSet());
			Msg("7fff7f", "已绑定 %s → 寻访。", "Bound %s to sweep.", key);
		else
			Msg("ff2020", "绑定失败：按键名格式如 SHIFT-T、F6。", "Bind failed — key names look like SHIFT-T, F6.");
		end
	else
		SmallWorld_Toggle();
	end
end;

------------------------------------------------------------------------
-- 目标右键菜单：「添加到江湖录」。挂法参照 social_diary 在本机验证过的
-- Menu.ModifyMenu 方案；名字在菜单打开时就解析好，回调闭包的是字符串
-- （unit 可能在菜单开着时消失）。自己不显示；密名不显示
------------------------------------------------------------------------

local MENU_TAGS = {
	"MENU_UNIT_PLAYER",
	"MENU_UNIT_ENEMY_PLAYER",
	"MENU_UNIT_PARTY",
	"MENU_UNIT_RAID_PLAYER",
	"MENU_UNIT_RAID",
	"MENU_UNIT_TARGET",
	"MENU_UNIT_FOCUS",
};

if Menu and Menu.ModifyMenu then
	for _, tag in ipairs(MENU_TAGS) do
		Menu.ModifyMenu(tag, function(_, rootDescription, contextData)
			if not contextData or contextData.isSelf then
				return;
			end
			local unit = contextData.unit;
			-- 只支持玩家：NPC 的右键菜单不再出现添加项
			if unit and UnitIsPlayer and not UnitIsPlayer(unit) then
				return;
			end
			-- 名字在菜单打开时就解析好，回调闭包的是字符串（unit 可能在菜单开着时消失）。
			-- 读不到（不是玩家/秘密值/空）就不显示
			local name = (unit and JoinUnitName(unit)) or ReadableName(contextData.name);
			if not name then
				return;
			end
			rootDescription:CreateDivider();
			rootDescription:CreateButton(T("添加到江湖录", "Add to Small World"), function()
				SmallWorld_AddName(name);
			end);
		end);
	end
end
