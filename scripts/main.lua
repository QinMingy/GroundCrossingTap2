-- ============================================================================
-- 《过街警卫乔》— 队列护送版
-- Crossing Guard Joe - Queue Escort Edition
-- 像素风 NanoVG 2D 游戏
-- ============================================================================

require "LuaScripts/Utilities/Sample"

local nvgContext = nil

-- ============================================================================
-- 配置表 (所有可调参数汇总在此)
-- ============================================================================
local CONFIG = {
    Title = "过街警卫乔",

    -- 小孩生成
    SpawnInterval = 1.0,       -- a: 入场间隔（秒）
    MaxChildren = 4,           -- b: 最大同时存在的小孩数量

    -- 队列跟随
    StopDistance = 40,         -- n: 停止距离阈值（像素）
    ResumeDistance = 60,       -- m: 恢复移动距离阈值（像素）

    -- 区域宽度
    SafeZoneWidth = 100,       -- 左侧安全区(出发区)宽度
    ArrivalZoneWidth = 80,     -- 右侧到达区宽度

    -- 车辆
    CarSpawnInterval = 1.2,    -- 车辆生成间隔（秒）
    CarSpeed = 180,            -- 车辆速度（像素/秒）
    CarWidth = 36,             -- 车辆宽度
    CarHeight = 50,            -- 车辆高度
    LaneCount = 3,             -- 车道数

    -- 游戏
    GameDuration = 60,         -- 游戏时长（秒）
    ChildSpeed = 60,           -- 小孩移动速度（像素/秒）
    GuardSpeed = 200,          -- 警卫移动速度（像素/秒）
    HighlightThreshold = 30,   -- 高亮距离阈值（像素）

    -- 角色尺寸
    ChildSize = 24,            -- 小孩尺寸（像素）
    GuardSize = 28,            -- 警卫尺寸（像素）

    -- 分数
    ScorePerChild = 10,        -- 每个小孩成功到达的分数
}

-- ============================================================================
-- 游戏状态
-- ============================================================================
local gameState = "playing"  -- playing, gameover
local score = 0
local timeRemaining = CONFIG.GameDuration
local spawnTimer = 0

-- 屏幕尺寸
local screenW = 0
local screenH = 0

-- 车道信息 (在 Start 中计算)
local lanes = {}          -- 每条车道的 X 中心坐标
local laneWidth = 0       -- 每条车道宽度
local roadLeftX = 0       -- 马路左边界
local roadRightX = 0      -- 马路右边界

-- 角色 Y 坐标
local childY = 0          -- 所有小孩的 Y 坐标
local guardY = 0          -- 警卫的 Y 坐标

-- 警卫
local guard = {
    x = 0,
}

-- 小孩列表
local children = {}

-- 车辆列表
local cars = {}

-- 车辆生成计时器（每条车道独立）
local carSpawnTimers = {}

-- 高亮的小孩索引
local highlightedChildIdx = nil

-- ============================================================================
-- 生命周期
-- ============================================================================

function Start()
    SampleStart()
    SampleInitMouseMode(MM_FREE)

    graphics.windowTitle = CONFIG.Title

    -- 创建 NanoVG 上下文
    nvgContext = nvgCreate(1)
    if nvgContext == nil then
        print("ERROR: Failed to create NanoVG context")
        return
    end

    -- 加载字体
    if nvgCreateFont(nvgContext, "sans", "Fonts/MiSans-Regular.ttf") == -1 then
        print("ERROR: Could not load font")
        return
    end

    -- 获取屏幕尺寸
    screenW = graphics:GetWidth()
    screenH = graphics:GetHeight()

    -- 计算布局
    CalculateLayout()

    -- 初始化游戏
    ResetGame()

    -- 订阅事件
    SubscribeToEvent(nvgContext, "NanoVGRender", "HandleRender")
    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("KeyDown", "HandleKeyDown")

    print("=== 《过街警卫乔》游戏启动 ===")
    print("控制: ←/→ 或 A/D 移动警卫, 空格切换高亮小孩的移动/停止")
end

function Stop()
    if nvgContext ~= nil then
        nvgDelete(nvgContext)
        nvgContext = nil
    end
end

-- ============================================================================
-- 布局计算
-- ============================================================================

function CalculateLayout()
    -- 马路区域
    roadLeftX = CONFIG.SafeZoneWidth
    roadRightX = screenW - CONFIG.ArrivalZoneWidth

    -- 车道宽度
    local roadWidth = roadRightX - roadLeftX
    laneWidth = roadWidth / CONFIG.LaneCount

    -- 每条车道中心
    lanes = {}
    for i = 1, CONFIG.LaneCount do
        lanes[i] = roadLeftX + (i - 0.5) * laneWidth
    end

    -- 角色 Y 坐标 (屏幕中下方)
    childY = screenH * 0.65
    guardY = childY - CONFIG.GuardSize - 10

    -- 初始化车辆生成计时器
    carSpawnTimers = {}
    for i = 1, CONFIG.LaneCount do
        carSpawnTimers[i] = math.random() * CONFIG.CarSpawnInterval
    end
end

-- ============================================================================
-- 游戏重置
-- ============================================================================

function ResetGame()
    score = 0
    timeRemaining = CONFIG.GameDuration
    spawnTimer = CONFIG.SpawnInterval  -- 立即可生成第一个小孩
    gameState = "playing"
    children = {}
    cars = {}
    highlightedChildIdx = nil

    -- 警卫初始位置（安全区中间）
    guard.x = CONFIG.SafeZoneWidth / 2

    -- 初始化车辆计时器（错开生成时间）
    for i = 1, CONFIG.LaneCount do
        carSpawnTimers[i] = math.random() * CONFIG.CarSpawnInterval * 0.5
    end
end

-- ============================================================================
-- 小孩管理
-- ============================================================================

function SpawnChild()
    if #children >= CONFIG.MaxChildren then return end

    local child = {
        x = CONFIG.ChildSize / 2 + 10,  -- 安全区左侧，刚好可见
        manualRequest = "move",          -- 手动请求: "move" 或 "stop"
        autoBlocked = false,             -- 自动阻挡标志
        alive = true,                    -- 是否存活
    }
    table.insert(children, child)
end

function GetEffectiveState(child)
    -- 有效移动状态 = 手动请求为move 且 自动阻挡未触发
    if child.manualRequest == "move" and not child.autoBlocked then
        return "move"
    end
    return "stop"
end

function UpdateAutoBlocking()
    -- 按 X 坐标排序索引（从左到右）
    -- 对每个小孩，找其正前方（X更大）且最近的小孩
    for i = 1, #children do
        local child = children[i]
        if not child.alive then goto continue_i end

        -- 找正前方最近的小孩
        local frontChild = nil
        local minDist = math.huge

        for j = 1, #children do
            if j ~= i and children[j].alive then
                local other = children[j]
                if other.x > child.x then
                    local dist = other.x - child.x
                    if dist < minDist then
                        minDist = dist
                        frontChild = other
                    end
                end
            end
        end

        -- 判断自动阻挡
        if frontChild then
            local frontState = GetEffectiveState(frontChild)
            local dist = frontChild.x - child.x

            if frontState == "stop" and dist < CONFIG.StopDistance then
                child.autoBlocked = true
            elseif dist >= CONFIG.ResumeDistance or frontState == "move" then
                child.autoBlocked = false
            end
            -- 在 n <= dist < m 之间维持当前状态（滞回效应）
        else
            child.autoBlocked = false
        end

        ::continue_i::
    end
end

-- ============================================================================
-- 更新循环
-- ============================================================================

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    local dt = eventData["TimeStep"]:GetFloat()

    -- 更新屏幕尺寸（响应式）
    local newW = graphics:GetWidth()
    local newH = graphics:GetHeight()
    if newW ~= screenW or newH ~= screenH then
        screenW = newW
        screenH = newH
        CalculateLayout()
    end

    if gameState == "playing" then
        UpdatePlaying(dt)
    end
end

function UpdatePlaying(dt)
    -- 倒计时
    timeRemaining = timeRemaining - dt
    if timeRemaining <= 0 then
        timeRemaining = 0
        gameState = "gameover"
        return
    end

    -- 警卫移动
    UpdateGuard(dt)

    -- 小孩生成
    spawnTimer = spawnTimer + dt
    if spawnTimer >= CONFIG.SpawnInterval and #children < CONFIG.MaxChildren then
        SpawnChild()
        spawnTimer = 0
    end

    -- 更新自动阻挡逻辑
    UpdateAutoBlocking()

    -- 小孩移动
    UpdateChildren(dt)

    -- 车辆生成与移动
    UpdateCars(dt)

    -- 碰撞检测
    CheckCollisions()

    -- 更新高亮
    UpdateHighlight()
end

function UpdateGuard(dt)
    local moveLeft = input:GetKeyDown(KEY_LEFT) or input:GetKeyDown(KEY_A)
    local moveRight = input:GetKeyDown(KEY_RIGHT) or input:GetKeyDown(KEY_D)

    if moveLeft then
        guard.x = guard.x - CONFIG.GuardSpeed * dt
    end
    if moveRight then
        guard.x = guard.x + CONFIG.GuardSpeed * dt
    end

    -- 限制范围（可以到安全区和到达区）
    guard.x = math.max(CONFIG.GuardSize / 2, math.min(screenW - CONFIG.GuardSize / 2, guard.x))
end

function UpdateChildren(dt)
    local needRespawn = false

    for i = #children, 1, -1 do
        local child = children[i]
        if not child.alive then goto continue_child end

        local state = GetEffectiveState(child)
        if state == "move" then
            child.x = child.x + CONFIG.ChildSpeed * dt
        end

        -- 检查是否到达右侧安全区
        local arrivalX = screenW - CONFIG.ArrivalZoneWidth
        if child.x >= arrivalX then
            score = score + CONFIG.ScorePerChild
            table.remove(children, i)
            needRespawn = true
        end

        ::continue_child::
    end

    -- 如果有小孩消失，立即补充（如果冷却完毕）
    if needRespawn and #children < CONFIG.MaxChildren then
        if spawnTimer >= CONFIG.SpawnInterval then
            SpawnChild()
            spawnTimer = 0
        end
    end
end

function UpdateCars(dt)
    -- 生成车辆
    for i = 1, CONFIG.LaneCount do
        carSpawnTimers[i] = carSpawnTimers[i] + dt
        if carSpawnTimers[i] >= CONFIG.CarSpawnInterval then
            carSpawnTimers[i] = 0
            -- 车辆在车道顶部生成
            local car = {
                x = lanes[i],
                y = -CONFIG.CarHeight,
                lane = i,
                speed = CONFIG.CarSpeed + math.random(-30, 30),
            }
            table.insert(cars, car)
        end
    end

    -- 移动车辆
    for i = #cars, 1, -1 do
        local car = cars[i]
        car.y = car.y + car.speed * dt

        -- 超出屏幕删除
        if car.y > screenH + CONFIG.CarHeight then
            table.remove(cars, i)
        end
    end
end

function CheckCollisions()
    local needRespawn = false

    for ci = #children, 1, -1 do
        local child = children[ci]
        if not child.alive then goto continue_col end

        -- 小孩碰撞框
        local cx = child.x
        local cy = childY
        local cHalfW = CONFIG.ChildSize / 2
        local cHalfH = CONFIG.ChildSize / 2

        for _, car in ipairs(cars) do
            -- 车辆碰撞框
            local carHalfW = CONFIG.CarWidth / 2
            local carHalfH = CONFIG.CarHeight / 2

            -- AABB 碰撞检测
            if math.abs(cx - car.x) < (cHalfW + carHalfW) and
               math.abs(cy - car.y) < (cHalfH + carHalfH) then
                -- 碰撞！小孩消失
                table.remove(children, ci)
                needRespawn = true
                goto continue_col
            end
        end

        ::continue_col::
    end

    -- 补充小孩
    if needRespawn and #children < CONFIG.MaxChildren then
        if spawnTimer >= CONFIG.SpawnInterval then
            SpawnChild()
            spawnTimer = 0
        end
    end
end

function UpdateHighlight()
    highlightedChildIdx = nil
    local minDist = CONFIG.HighlightThreshold

    for i = 1, #children do
        local child = children[i]
        if child.alive then
            local dist = math.abs(guard.x - child.x)
            if dist < minDist then
                minDist = dist
                highlightedChildIdx = i
            end
        end
    end
end

-- ============================================================================
-- 按键处理
-- ============================================================================

---@param eventType string
---@param eventData KeyDownEventData
function HandleKeyDown(eventType, eventData)
    local key = eventData["Key"]:GetInt()

    if gameState == "playing" then
        -- 空格：切换高亮小孩的手动请求
        if key == KEY_SPACE then
            if highlightedChildIdx and children[highlightedChildIdx] then
                local child = children[highlightedChildIdx]
                if child.manualRequest == "move" then
                    child.manualRequest = "stop"
                else
                    child.manualRequest = "move"
                end
            end
        end
    elseif gameState == "gameover" then
        -- 任意键重新开始
        if key == KEY_SPACE or key == KEY_RETURN then
            ResetGame()
        end
    end
end

-- ============================================================================
-- 渲染
-- ============================================================================

function HandleRender(eventType, eventData)
    if nvgContext == nil then return end

    local ctx = nvgContext

    -- 使用物理像素坐标，DPR=1.0（与 Flappy Bird 示例一致）
    nvgBeginFrame(ctx, screenW, screenH, 1.0)

    DrawBackground(ctx)
    DrawRoad(ctx)
    DrawCars(ctx)
    DrawChildren(ctx)
    DrawGuard(ctx)
    DrawHUD(ctx)

    if gameState == "gameover" then
        DrawGameOver(ctx)
    end

    nvgEndFrame(ctx)
end

-- ============================================================================
-- 绘制函数（像素风）
-- ============================================================================

function DrawBackground(ctx)
    -- 左侧安全区 (绿色草地)
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, CONFIG.SafeZoneWidth, screenH)
    nvgFillColor(ctx, nvgRGBA(100, 180, 80, 255))
    nvgFill(ctx)

    -- 右侧到达区 (绿色草地)
    nvgBeginPath(ctx)
    nvgRect(ctx, screenW - CONFIG.ArrivalZoneWidth, 0, CONFIG.ArrivalZoneWidth, screenH)
    nvgFillColor(ctx, nvgRGBA(100, 200, 100, 255))
    nvgFill(ctx)

    -- 像素风草地纹理 (左侧)
    nvgFillColor(ctx, nvgRGBA(80, 160, 60, 255))
    for gy = 0, screenH, 16 do
        for gx = 0, CONFIG.SafeZoneWidth - 8, 16 do
            if (gx + gy) % 32 == 0 then
                nvgBeginPath(ctx)
                nvgRect(ctx, gx, gy, 8, 8)
                nvgFill(ctx)
            end
        end
    end

    -- 像素风草地纹理 (右侧)
    nvgFillColor(ctx, nvgRGBA(80, 180, 80, 255))
    local rightStart = screenW - CONFIG.ArrivalZoneWidth
    for gy = 0, screenH, 16 do
        for gx = rightStart, screenW - 8, 16 do
            if (gx + gy) % 32 == 0 then
                nvgBeginPath(ctx)
                nvgRect(ctx, gx, gy, 8, 8)
                nvgFill(ctx)
            end
        end
    end
end

function DrawRoad(ctx)
    -- 马路背景（灰色）
    nvgBeginPath(ctx)
    nvgRect(ctx, roadLeftX, 0, roadRightX - roadLeftX, screenH)
    nvgFillColor(ctx, nvgRGBA(80, 80, 90, 255))
    nvgFill(ctx)

    -- 车道分割线（白色虚线）
    nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, 180))
    nvgStrokeWidth(ctx, 3)
    for i = 1, CONFIG.LaneCount - 1 do
        local lx = roadLeftX + i * laneWidth
        for dy = 0, screenH, 40 do
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, lx, dy)
            nvgLineTo(ctx, lx, dy + 20)
            nvgStroke(ctx)
        end
    end

    -- 马路边界线（黄色）
    nvgStrokeColor(ctx, nvgRGBA(255, 200, 50, 255))
    nvgStrokeWidth(ctx, 4)
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, roadLeftX, 0)
    nvgLineTo(ctx, roadLeftX, screenH)
    nvgStroke(ctx)

    nvgBeginPath(ctx)
    nvgMoveTo(ctx, roadRightX, 0)
    nvgLineTo(ctx, roadRightX, screenH)
    nvgStroke(ctx)

    -- 小孩行走路径线（淡色指引线）
    nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, 40))
    nvgStrokeWidth(ctx, 2)
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, 0, childY)
    nvgLineTo(ctx, screenW, childY)
    nvgStroke(ctx)
end

function DrawCars(ctx)
    for _, car in ipairs(cars) do
        local cx = car.x
        local cy = car.y
        local hw = CONFIG.CarWidth / 2
        local hh = CONFIG.CarHeight / 2

        -- 像素风车身
        nvgBeginPath(ctx)
        nvgRect(ctx, cx - hw, cy - hh, CONFIG.CarWidth, CONFIG.CarHeight)
        nvgFillColor(ctx, nvgRGBA(220, 60, 60, 255))
        nvgFill(ctx)

        -- 车顶（深色）
        nvgBeginPath(ctx)
        nvgRect(ctx, cx - hw + 4, cy - hh + 8, CONFIG.CarWidth - 8, CONFIG.CarHeight * 0.35)
        nvgFillColor(ctx, nvgRGBA(160, 40, 40, 255))
        nvgFill(ctx)

        -- 车窗（蓝色）
        nvgBeginPath(ctx)
        nvgRect(ctx, cx - hw + 6, cy - hh + 10, CONFIG.CarWidth - 12, 12)
        nvgFillColor(ctx, nvgRGBA(100, 180, 255, 255))
        nvgFill(ctx)

        -- 车轮（黑色像素块）
        nvgFillColor(ctx, nvgRGBA(30, 30, 30, 255))
        -- 左上轮
        nvgBeginPath(ctx)
        nvgRect(ctx, cx - hw - 2, cy - hh + 6, 4, 8)
        nvgFill(ctx)
        -- 右上轮
        nvgBeginPath(ctx)
        nvgRect(ctx, cx + hw - 2, cy - hh + 6, 4, 8)
        nvgFill(ctx)
        -- 左下轮
        nvgBeginPath(ctx)
        nvgRect(ctx, cx - hw - 2, cy + hh - 14, 4, 8)
        nvgFill(ctx)
        -- 右下轮
        nvgBeginPath(ctx)
        nvgRect(ctx, cx + hw - 2, cy + hh - 14, 4, 8)
        nvgFill(ctx)

        -- 像素风轮廓
        nvgBeginPath(ctx)
        nvgRect(ctx, cx - hw, cy - hh, CONFIG.CarWidth, CONFIG.CarHeight)
        nvgStrokeColor(ctx, nvgRGBA(0, 0, 0, 200))
        nvgStrokeWidth(ctx, 2)
        nvgStroke(ctx)
    end
end

function DrawChildren(ctx)
    for i, child in ipairs(children) do
        if not child.alive then goto continue_draw end

        local cx = child.x
        local cy = childY
        local hs = CONFIG.ChildSize / 2

        -- 高亮描边
        if i == highlightedChildIdx then
            nvgBeginPath(ctx)
            nvgRect(ctx, cx - hs - 4, cy - hs - 4, CONFIG.ChildSize + 8, CONFIG.ChildSize + 8)
            nvgStrokeColor(ctx, nvgRGBA(255, 215, 0, 255))
            nvgStrokeWidth(ctx, 3)
            nvgStroke(ctx)

            -- 金色光晕
            nvgBeginPath(ctx)
            nvgRect(ctx, cx - hs - 4, cy - hs - 4, CONFIG.ChildSize + 8, CONFIG.ChildSize + 8)
            nvgFillColor(ctx, nvgRGBA(255, 215, 0, 30))
            nvgFill(ctx)
        end

        -- 像素风小孩身体
        local state = GetEffectiveState(child)
        local bodyColor
        if state == "move" then
            bodyColor = nvgRGBA(80, 180, 255, 255)  -- 蓝色 = 移动中
        else
            bodyColor = nvgRGBA(255, 150, 80, 255)  -- 橙色 = 停止
        end

        -- 身体
        nvgBeginPath(ctx)
        nvgRect(ctx, cx - hs, cy - hs, CONFIG.ChildSize, CONFIG.ChildSize)
        nvgFillColor(ctx, bodyColor)
        nvgFill(ctx)

        -- 头部（稍浅色圆形）
        nvgBeginPath(ctx)
        nvgRect(ctx, cx - 5, cy - hs - 8, 10, 10)
        nvgFillColor(ctx, nvgRGBA(255, 220, 180, 255))
        nvgFill(ctx)

        -- 眼睛
        nvgFillColor(ctx, nvgRGBA(0, 0, 0, 255))
        nvgBeginPath(ctx)
        nvgRect(ctx, cx - 3, cy - hs - 5, 2, 2)
        nvgFill(ctx)
        nvgBeginPath(ctx)
        nvgRect(ctx, cx + 1, cy - hs - 5, 2, 2)
        nvgFill(ctx)

        -- 像素轮廓
        nvgBeginPath(ctx)
        nvgRect(ctx, cx - hs, cy - hs, CONFIG.ChildSize, CONFIG.ChildSize)
        nvgStrokeColor(ctx, nvgRGBA(0, 0, 0, 180))
        nvgStrokeWidth(ctx, 2)
        nvgStroke(ctx)

        -- 状态指示器（头顶箭头或停止符号）
        if child.manualRequest == "move" then
            -- 绿色右箭头
            nvgFillColor(ctx, nvgRGBA(50, 220, 50, 255))
            nvgBeginPath(ctx)
            nvgMoveTo(ctx, cx + 6, cy - hs - 14)
            nvgLineTo(ctx, cx + 12, cy - hs - 10)
            nvgLineTo(ctx, cx + 6, cy - hs - 6)
            nvgClosePath(ctx)
            nvgFill(ctx)
        else
            -- 红色停止方块
            nvgBeginPath(ctx)
            nvgRect(ctx, cx - 4, cy - hs - 14, 8, 8)
            nvgFillColor(ctx, nvgRGBA(255, 60, 60, 255))
            nvgFill(ctx)
        end

        ::continue_draw::
    end
end

function DrawGuard(ctx)
    local gx = guard.x
    local gy = guardY
    local gs = CONFIG.GuardSize / 2

    -- 像素风警卫身体（深蓝色制服）
    nvgBeginPath(ctx)
    nvgRect(ctx, gx - gs, gy - gs, CONFIG.GuardSize, CONFIG.GuardSize)
    nvgFillColor(ctx, nvgRGBA(40, 60, 140, 255))
    nvgFill(ctx)

    -- 帽子（标志性的警卫帽）
    nvgBeginPath(ctx)
    nvgRect(ctx, gx - gs - 2, gy - gs - 10, CONFIG.GuardSize + 4, 6)
    nvgFillColor(ctx, nvgRGBA(30, 40, 100, 255))
    nvgFill(ctx)
    -- 帽顶
    nvgBeginPath(ctx)
    nvgRect(ctx, gx - 6, gy - gs - 16, 12, 8)
    nvgFillColor(ctx, nvgRGBA(30, 40, 100, 255))
    nvgFill(ctx)
    -- 帽徽（金色）
    nvgBeginPath(ctx)
    nvgRect(ctx, gx - 2, gy - gs - 14, 4, 4)
    nvgFillColor(ctx, nvgRGBA(255, 215, 0, 255))
    nvgFill(ctx)

    -- 脸部
    nvgBeginPath(ctx)
    nvgRect(ctx, gx - 6, gy - gs + 2, 12, 10)
    nvgFillColor(ctx, nvgRGBA(255, 210, 170, 255))
    nvgFill(ctx)

    -- 眼睛
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, 255))
    nvgBeginPath(ctx)
    nvgRect(ctx, gx - 4, gy - gs + 5, 3, 3)
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgRect(ctx, gx + 1, gy - gs + 5, 3, 3)
    nvgFill(ctx)

    -- 停止标志（手持的牌子）
    nvgBeginPath(ctx)
    nvgRect(ctx, gx + gs + 2, gy - 10, 3, 20)
    nvgFillColor(ctx, nvgRGBA(120, 80, 40, 255))
    nvgFill(ctx)
    -- STOP 牌（八角形简化为圆形）
    nvgBeginPath(ctx)
    nvgCircle(ctx, gx + gs + 3, gy - 14, 8)
    nvgFillColor(ctx, nvgRGBA(255, 40, 40, 255))
    nvgFill(ctx)
    -- STOP 文字
    nvgFontFace(ctx, "sans")
    nvgFontSize(ctx, 7)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgText(ctx, gx + gs + 3, gy - 14, "停", nil)

    -- 轮廓
    nvgBeginPath(ctx)
    nvgRect(ctx, gx - gs, gy - gs, CONFIG.GuardSize, CONFIG.GuardSize)
    nvgStrokeColor(ctx, nvgRGBA(0, 0, 0, 200))
    nvgStrokeWidth(ctx, 2)
    nvgStroke(ctx)

    -- 高亮指示线（从警卫到高亮小孩）
    if highlightedChildIdx and children[highlightedChildIdx] then
        local child = children[highlightedChildIdx]
        nvgStrokeColor(ctx, nvgRGBA(255, 215, 0, 100))
        nvgStrokeWidth(ctx, 2)
        nvgBeginPath(ctx)
        nvgMoveTo(ctx, gx, gy + gs)
        nvgLineTo(ctx, child.x, childY - CONFIG.ChildSize / 2)
        nvgStroke(ctx)
    end
end

function DrawHUD(ctx)
    nvgFontFace(ctx, "sans")

    -- 顶部 HUD 背景
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, screenW, 40)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, 180))
    nvgFill(ctx)

    -- 倒计时
    nvgFontSize(ctx, 20)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
    local timeColor
    if timeRemaining <= 10 then
        timeColor = nvgRGBA(255, 80, 80, 255)
    else
        timeColor = nvgRGBA(255, 255, 255, 255)
    end
    nvgFillColor(ctx, timeColor)
    nvgText(ctx, screenW / 2, 20, string.format("时间: %d", math.ceil(timeRemaining)), nil)

    -- 分数
    nvgTextAlign(ctx, NVG_ALIGN_LEFT + NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(255, 215, 0, 255))
    nvgText(ctx, 10, 20, string.format("分数: %d", score), nil)

    -- 小孩数量
    nvgTextAlign(ctx, NVG_ALIGN_RIGHT + NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(200, 220, 255, 255))
    nvgText(ctx, screenW - 10, 20, string.format("小孩: %d/%d", #children, CONFIG.MaxChildren), nil)

    -- 底部控制说明
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, screenH - 30, screenW, 30)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, 150))
    nvgFill(ctx)

    nvgFontSize(ctx, 13)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(200, 200, 200, 255))
    nvgText(ctx, screenW / 2, screenH - 15,
        "←/→ 或 A/D 移动警卫 | 高亮小孩后按空格切换 移动/停止", nil)

    -- 图例
    local legendY = screenH - 55
    nvgFontSize(ctx, 11)
    nvgTextAlign(ctx, NVG_ALIGN_LEFT + NVG_ALIGN_MIDDLE)

    -- 移动中图例
    nvgBeginPath(ctx)
    nvgRect(ctx, 10, legendY - 5, 10, 10)
    nvgFillColor(ctx, nvgRGBA(80, 180, 255, 255))
    nvgFill(ctx)
    nvgFillColor(ctx, nvgRGBA(200, 200, 200, 255))
    nvgText(ctx, 24, legendY, "=移动", nil)

    -- 停止图例
    nvgBeginPath(ctx)
    nvgRect(ctx, 70, legendY - 5, 10, 10)
    nvgFillColor(ctx, nvgRGBA(255, 150, 80, 255))
    nvgFill(ctx)
    nvgFillColor(ctx, nvgRGBA(200, 200, 200, 255))
    nvgText(ctx, 84, legendY, "=停止", nil)
end

function DrawGameOver(ctx)
    -- 半透明遮罩
    nvgBeginPath(ctx)
    nvgRect(ctx, 0, 0, screenW, screenH)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, 160))
    nvgFill(ctx)

    -- 面板
    local panelW = 300
    local panelH = 200
    local px = (screenW - panelW) / 2
    local py = (screenH - panelH) / 2

    nvgBeginPath(ctx)
    nvgRect(ctx, px, py, panelW, panelH)
    nvgFillColor(ctx, nvgRGBA(30, 30, 50, 240))
    nvgFill(ctx)

    -- 金色边框
    nvgBeginPath(ctx)
    nvgRect(ctx, px, py, panelW, panelH)
    nvgStrokeColor(ctx, nvgRGBA(255, 215, 0, 255))
    nvgStrokeWidth(ctx, 3)
    nvgStroke(ctx)

    -- 时间到文字
    nvgFontFace(ctx, "sans")
    nvgFontSize(ctx, 32)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(255, 100, 80, 255))
    nvgText(ctx, screenW / 2, py + 50, "时间到!", nil)

    -- 最终分数
    nvgFontSize(ctx, 24)
    nvgFillColor(ctx, nvgRGBA(255, 215, 0, 255))
    nvgText(ctx, screenW / 2, py + 100, string.format("最终得分: %d", score), nil)

    -- 重新开始提示
    nvgFontSize(ctx, 16)
    nvgFillColor(ctx, nvgRGBA(200, 200, 200, 255))
    nvgText(ctx, screenW / 2, py + 150, "按 空格 或 回车 重新开始", nil)
end
