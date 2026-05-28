-- ============================================================================
-- 游戏开始页面 (Game Start Menu)
-- 功能: 标题动画、开始按钮、设置面板、背景粒子效果
-- ============================================================================

local UI = require("urhox-libs/UI")

-- ============================================================================
-- 全局变量
-- ============================================================================
local uiRoot_ = nil
local particles_ = {}       -- 背景装饰粒子
local titleTime_ = 0        -- 标题动画计时器
local gameStarted_ = false

-- 游戏配置
local CONFIG = {
    Title = "星际冒险",
    Subtitle = "STAR ADVENTURE",
    ParticleCount = 30,
}

-- ============================================================================
-- 自定义粒子背景 Widget
-- ============================================================================
local ParticleBG = UI.Widget:Extend("ParticleBG")

function ParticleBG:Init(props)
    props = props or {}
    props.width = props.width or "100%"
    props.height = props.height or "100%"
    props.position = "absolute"
    props.top = 0
    props.left = 0
    props.pointerEvents = "none"
    UI.Widget.Init(self, props)
end

function ParticleBG:Render(nvg)
    local l = self:GetAbsoluteLayout()
    local w, h = l.w, l.h

    -- 深色渐变背景
    local bgPaint = nvgLinearGradient(nvg, l.x, l.y, l.x, l.y + h,
        nvgRGBA(5, 10, 30, 255),
        nvgRGBA(15, 25, 60, 255))
    nvgBeginPath(nvg)
    nvgRect(nvg, l.x, l.y, w, h)
    nvgFillPaint(nvg, bgPaint)
    nvgFill(nvg)

    -- 绘制闪烁粒子（归一化坐标 → 实际像素）
    for i = 1, #particles_ do
        local p = particles_[i]
        local twinkleAlpha = (math.sin(p.twinkle) * 0.5 + 0.5) * p.alpha
        nvgBeginPath(nvg)
        nvgCircle(nvg, l.x + p.x * w, l.y + p.y * h, p.size)
        nvgFillColor(nvg, nvgRGBA(180, 200, 255, math.floor(twinkleAlpha)))
        nvgFill(nvg)
    end
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function Start()
    graphics.windowTitle = CONFIG.Title

    -- 初始化 UI 系统
    UI.Init({
        fonts = {
            { family = "sans", weights = {
                normal = "Fonts/MiSans-Regular.ttf",
            } }
        },
        scale = UI.Scale.DEFAULT,
    })

    -- 初始化粒子
    InitParticles()

    -- 创建 UI
    CreateUI()

    -- 订阅更新事件
    SubscribeToEvent("Update", "HandleUpdate")

    print("=== Game Menu Started ===")
end

function Stop()
    UI.Shutdown()
end

-- ============================================================================
-- 背景粒子系统
-- ============================================================================

function InitParticles()
    -- 使用 0~1 归一化坐标，渲染时再乘以实际尺寸
    for i = 1, CONFIG.ParticleCount do
        particles_[i] = {
            x = math.random(),
            y = math.random(),
            size = math.random() * 3 + 1,
            speed = (math.random() * 20 + 10) / 800, -- 归一化速度
            alpha = math.random() * 150 + 50,
            twinkle = math.random() * 6.28,
        }
    end
end

-- ============================================================================
-- UI 构建
-- ============================================================================

function CreateUI()
    uiRoot_ = UI.Panel {
        id = "menuRoot",
        width = "100%",
        height = "100%",
        justifyContent = "center",
        alignItems = "center",
        children = {
            -- 粒子背景（自定义 Widget，渲染在最底层）
            ParticleBG {},

            -- 主菜单容器
            UI.Panel {
                id = "menuContainer",
                width = "90%",
                maxWidth = 400,
                padding = { 48, 32, 40, 32 },
                gap = 16,
                alignItems = "center",
                backgroundColor = { 15, 20, 40, 200 },
                borderRadius = 24,
                borderWidth = 1,
                borderColor = { 100, 140, 255, 60 },
                boxShadow = {
                    { x = 0, y = 8, blur = 32, spread = 0, color = { 0, 0, 0, 100 } },
                    { x = 0, y = 0, blur = 60, spread = 0, color = { 80, 120, 255, 30 } },
                },
                children = {
                    -- 游戏标题
                    UI.Label {
                        id = "gameTitle",
                        text = CONFIG.Title,
                        fontSize = 32,
                        fontColor = { 255, 255, 255, 255 },
                        textShadow = { offsetX = 0, offsetY = 2, blur = 8, color = { 100, 150, 255, 180 } },
                    },

                    -- 副标题
                    UI.Label {
                        text = CONFIG.Subtitle,
                        fontSize = 12,
                        fontColor = { 140, 170, 255, 180 },
                        letterSpacing = 4,
                        marginBottom = 24,
                    },

                    -- 分割线
                    UI.Divider {
                        orientation = "horizontal",
                        color = { 100, 140, 255, 40 },
                        spacing = 8,
                    },

                    -- 开始游戏按钮
                    UI.Button {
                        id = "btnStart",
                        text = "开始游戏",
                        width = "100%",
                        height = 52,
                        fontSize = 18,
                        backgroundColor = { 60, 120, 255, 255 },
                        hoverBackgroundColor = { 80, 140, 255, 255 },
                        pressedBackgroundColor = { 40, 100, 220, 255 },
                        textColor = { 255, 255, 255, 255 },
                        borderRadius = 12,
                        transition = "backgroundColor 0.2s easeOut, scale 0.1s easeOut",
                        onClick = function(self)
                            OnStartGame()
                        end,
                    },

                    -- 设置按钮
                    UI.Button {
                        id = "btnSettings",
                        text = "游戏设置",
                        width = "100%",
                        height = 44,
                        fontSize = 15,
                        backgroundColor = { 40, 50, 80, 200 },
                        hoverBackgroundColor = { 50, 65, 100, 220 },
                        pressedBackgroundColor = { 30, 40, 70, 255 },
                        textColor = { 180, 200, 255, 255 },
                        borderRadius = 10,
                        borderWidth = 1,
                        borderColor = { 80, 110, 200, 80 },
                        transition = "backgroundColor 0.2s easeOut",
                        onClick = function(self)
                            OnOpenSettings()
                        end,
                    },

                    -- 关于按钮
                    UI.Button {
                        id = "btnAbout",
                        text = "关于游戏",
                        width = "100%",
                        height = 44,
                        fontSize = 15,
                        backgroundColor = { 40, 50, 80, 200 },
                        hoverBackgroundColor = { 50, 65, 100, 220 },
                        pressedBackgroundColor = { 30, 40, 70, 255 },
                        textColor = { 180, 200, 255, 255 },
                        borderRadius = 10,
                        borderWidth = 1,
                        borderColor = { 80, 110, 200, 80 },
                        transition = "backgroundColor 0.2s easeOut",
                        onClick = function(self)
                            OnShowAbout()
                        end,
                    },

                    -- 底部版本信息
                    UI.Label {
                        text = "v1.0.0",
                        fontSize = 10,
                        fontColor = { 100, 120, 160, 120 },
                        marginTop = 16,
                    },
                }
            },
        }
    }

    UI.SetRoot(uiRoot_)
end

-- ============================================================================
-- 按钮事件处理
-- ============================================================================

function OnStartGame()
    gameStarted_ = true
    print("Game Starting!")

    -- 显示开始提示
    UI.Toast.Show("游戏开始！", {
        variant = "success",
        duration = 2,
        position = "top",
    })
end

function OnOpenSettings()
    print("Opening settings...")

    local modal = UI.Modal {
        title = "游戏设置",
        size = "sm",
        showCloseButton = true,
    }

    local content = UI.Panel {
        width = "100%",
        gap = 16,
        padding = 8,
        children = {
            -- 音量设置
            UI.Panel {
                width = "100%",
                gap = 8,
                children = {
                    UI.Label {
                        text = "音乐音量",
                        fontSize = 14,
                        fontColor = { 200, 210, 230, 255 },
                    },
                    UI.Slider {
                        value = 80,
                        min = 0,
                        max = 100,
                        onChange = function(self, v)
                            print("Music volume: " .. math.floor(v))
                        end,
                    },
                }
            },

            -- 音效设置
            UI.Panel {
                width = "100%",
                gap = 8,
                children = {
                    UI.Label {
                        text = "音效音量",
                        fontSize = 14,
                        fontColor = { 200, 210, 230, 255 },
                    },
                    UI.Slider {
                        value = 100,
                        min = 0,
                        max = 100,
                        onChange = function(self, v)
                            print("SFX volume: " .. math.floor(v))
                        end,
                    },
                }
            },

            -- 振动开关
            UI.Panel {
                width = "100%",
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                children = {
                    UI.Label {
                        text = "触感振动",
                        fontSize = 14,
                        fontColor = { 200, 210, 230, 255 },
                    },
                    UI.Toggle {
                        checked = true,
                        onChange = function(self, checked)
                            print("Vibration: " .. tostring(checked))
                        end,
                    },
                }
            },
        }
    }

    modal:AddContent(content)
    modal:Open()
end

function OnShowAbout()
    UI.Modal.Alert({
        title = "关于游戏",
        message = "星际冒险 v1.0.0\n\n一款充满乐趣的太空探索游戏。\n\n使用 UrhoX 引擎开发。",
    })
end

-- ============================================================================
-- 更新循环
-- ============================================================================

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    local dt = eventData["TimeStep"]:GetFloat()

    titleTime_ = titleTime_ + dt

    -- 更新粒子（归一化坐标，0~1 范围）
    for i = 1, #particles_ do
        local p = particles_[i]
        p.y = p.y - p.speed * dt
        p.twinkle = p.twinkle + dt * 2
        if p.y < -0.01 then
            p.y = 1.01
            p.x = math.random()
        end
    end
end


