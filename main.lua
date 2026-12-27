local mod = RegisterMod("Hidden Room Marker", 1)
local game = Game()

local marked = false
local doorOutlineEnabled = false
local altPressedLastFrame = false  -- 防止右 Alt 持续触发
local ctrlPressedLastFrame = false -- 防止右 Ctrl 持续触发
local addedFlagsByRoom = {}        -- 记录本次标记新增的 DisplayFlags，用于取消标记时恢复

local doorOutlineSprite = nil
local outlineSpriteInitialized = false

-- 显示房间格子(1 << 0) + 显示房间图标(1 << 2)
local REVEAL_FLAGS = (1 << 0) | (1 << 2)

local TARGET_ROOM_TYPES = {
    [RoomType.ROOM_SECRET] = true,
    [RoomType.ROOM_SUPERSECRET] = true,
    [RoomType.ROOM_ULTRASECRET] = true,
}

local FORBIDDEN_SECRET_NEIGHBOR_TYPES = {
    [RoomType.ROOM_BOSS] = true,
    [RoomType.ROOM_BOSSRUSH] = true,
    [RoomType.ROOM_DEVIL] = true,
    [RoomType.ROOM_ANGEL] = true,
    [RoomType.ROOM_BLACK_MARKET] = true,
    [RoomType.ROOM_ERROR] = true,
    [RoomType.ROOM_SECRET] = true,
    [RoomType.ROOM_SUPERSECRET] = true,
    [RoomType.ROOM_ULTRASECRET] = true,
}

-- DoorSlot 对应的门框旋转角度（默认朝上为 0 度，顺时针旋转）
local SLOT_ROTATION = {
    [DoorSlot.LEFT0] = 270,
    [DoorSlot.UP0] = 0,
    [DoorSlot.RIGHT0] = 90,
    [DoorSlot.DOWN0] = 180,
    [DoorSlot.LEFT1] = 270,
    [DoorSlot.UP1] = 0,
    [DoorSlot.RIGHT1] = 90,
    [DoorSlot.DOWN1] = 180,
}

-- 从门位向房间内部偏移一格（40 单位）的向量，用于检测门前是否被石头/深坑堵住
local SLOT_INWARD_OFFSET = {
    [DoorSlot.LEFT0] = Vector(40, 0),
    [DoorSlot.UP0] = Vector(0, 40),
    [DoorSlot.RIGHT0] = Vector(-40, 0),
    [DoorSlot.DOWN0] = Vector(0, -40),
    [DoorSlot.LEFT1] = Vector(40, 0),
    [DoorSlot.UP1] = Vector(0, 40),
    [DoorSlot.RIGHT1] = Vector(-40, 0),
    [DoorSlot.DOWN1] = Vector(0, -40),
}

local ORTHOGONAL_DIRS = { {-1, 0}, {1, 0}, {0, -1}, {0, 1} }

-- 各 RoomShape 下，每个 DoorSlot (0..7 -> 下标 1..8) 相对于 SafeGridIndex 的邻居格偏移 {dx, dy}
local ROOM_SHAPE_DOOR_OFFSETS = {
    [RoomShape.ROOMSHAPE_1x1] = { {-1, 0}, {0, -1}, {1, 0}, {0, 1}, nil, nil, nil, nil },
    [RoomShape.ROOMSHAPE_IH]  = { {-1, 0}, nil, {1, 0}, nil, nil, nil, nil, nil },
    [RoomShape.ROOMSHAPE_IV]  = { nil, {0, -1}, nil, {0, 1}, nil, nil, nil, nil },
    [RoomShape.ROOMSHAPE_1x2] = { {-1, 0}, {0, -1}, {1, 0}, {0, 2}, {-1, 1}, nil, {1, 1}, nil },
    [RoomShape.ROOMSHAPE_IIV] = { nil, {0, -1}, nil, {0, 2}, nil, nil, nil, nil },
    [RoomShape.ROOMSHAPE_2x1] = { {-1, 0}, {0, -1}, {2, 0}, {0, 1}, nil, {1, -1}, nil, {1, 1} },
    [RoomShape.ROOMSHAPE_IIH] = { {-1, 0}, nil, {2, 0}, nil, nil, nil, nil, nil },
    [RoomShape.ROOMSHAPE_2x2] = { {-1, 0}, {0, -1}, {2, 0}, {0, 2}, {-1, 1}, {1, -1}, {2, 1}, {1, 2} },
    [RoomShape.ROOMSHAPE_LTL] = { {-1, 0}, {-1, 0}, {1, 0}, {-1, 2}, {-2, 1}, {0, -1}, {1, 1}, {0, 2} },
    [RoomShape.ROOMSHAPE_LTR] = { {-1, 0}, {0, -1}, {1, 0}, {0, 2}, {-1, 1}, {1, 0}, {2, 1}, {1, 2} },
    [RoomShape.ROOMSHAPE_LBL] = { {-1, 0}, {0, -1}, {2, 0}, {0, 1}, {0, 1}, {1, -1}, {2, 1}, {1, 2} },
    [RoomShape.ROOMSHAPE_LBR] = { {-1, 0}, {0, -1}, {2, 0}, {0, 2}, {-1, 1}, {1, -1}, {1, 1}, {1, 1} },
}

-- 兼容 Repentance+ v1.9.7.19+（键盘 ControllerIndex 变为 -2）以及旧版（0）
local function isKeyboardPressed(key)
    return Input.IsButtonPressed(key, -2) or Input.IsButtonPressed(key, 0)
end

-- 同步更新原生 RoomDescriptor 与 MinimapAPI（若已安装）的 DisplayFlags
local function setRoomDisplayFlags(roomDesc, newFlags)
    roomDesc.DisplayFlags = newFlags
    if MinimapAPI and MinimapAPI.GetRoomByIdx then
        local minimapRoom = MinimapAPI:GetRoomByIdx(roomDesc.SafeGridIndex)
        if minimapRoom and minimapRoom.SetDisplayFlags then
            minimapRoom:SetDisplayFlags(newFlags)
        end
    end
end

-- 标记或取消标记隐藏房间（普通隐藏房、超级隐藏房、红色隐藏房）
function mod:MarkHiddenRooms(enable)
    local level = game:GetLevel()
    local rooms = level:GetRooms()

    if enable then
        -- 如果所有未访问的隐藏房都已经处于显示状态（例如热重载前已开启），直接转为关闭，避免需要按两次
        local anyHidden = false
        for i = 0, rooms.Size - 1 do
            local constDesc = rooms:Get(i)
            if constDesc and constDesc.Data and TARGET_ROOM_TYPES[constDesc.Data.Type] then
                local roomDesc = level:GetRoomByIdx(constDesc.SafeGridIndex)
                if roomDesc and roomDesc.VisitedCount == 0 and ((roomDesc.DisplayFlags or 0) & REVEAL_FLAGS) ~= REVEAL_FLAGS then
                    anyHidden = true
                    break
                end
            end
        end
        if not anyHidden then
            marked = false
            enable = false
        end
    end

    if enable then
        addedFlagsByRoom = {}
        for i = 0, rooms.Size - 1 do
            local constDesc = rooms:Get(i)
            if constDesc and constDesc.Data and TARGET_ROOM_TYPES[constDesc.Data.Type] then
                local idx = constDesc.SafeGridIndex
                local roomDesc = level:GetRoomByIdx(idx)
                if roomDesc and roomDesc.Data then
                    local oldFlags = roomDesc.DisplayFlags or 0
                    local added = REVEAL_FLAGS & (~oldFlags)
                    if added ~= 0 then
                        addedFlagsByRoom[idx] = added
                        setRoomDisplayFlags(roomDesc, oldFlags | REVEAL_FLAGS)
                    end
                end
            end
        end
        level:UpdateVisibility()
        Isaac.DebugString("Secret, Super Secret & Ultra Secret Rooms Marked on this floor!")
    else
        for i = 0, rooms.Size - 1 do
            local constDesc = rooms:Get(i)
            if constDesc and constDesc.Data and TARGET_ROOM_TYPES[constDesc.Data.Type] then
                local idx = constDesc.SafeGridIndex
                local roomDesc = level:GetRoomByIdx(idx)
                if roomDesc and roomDesc.Data and roomDesc.VisitedCount == 0 then
                    local added = addedFlagsByRoom[idx]
                    local curFlags = roomDesc.DisplayFlags or 0
                    local newFlags = added and (curFlags & (~added)) or (curFlags & (~REVEAL_FLAGS))
                    setRoomDisplayFlags(roomDesc, newFlags)
                end
            end
        end
        addedFlagsByRoom = {}
        level:UpdateVisibility()
        Isaac.DebugString("Secret, Super Secret & Ultra Secret Rooms Unmarked.")
    end
end

-- 初始化门框轮廓 Sprite：直接复用原版该隐魂石 / 红钥匙的 EffectVariant.DOOR_OUTLINE
local function ensureOutlineSprite()
    if outlineSpriteInitialized then
        return doorOutlineSprite
    end
    outlineSpriteInitialized = true

    local sprite = Sprite()
    local loaded = false

    if EffectVariant and EffectVariant.DOOR_OUTLINE then
        local tmp = Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.DOOR_OUTLINE, 0, Vector.Zero, Vector.Zero, nil)
        if tmp then
            local tmpSprite = tmp:GetSprite()
            local filename = tmpSprite and tmpSprite:GetFilename() or ""
            local anim = tmpSprite and tmpSprite:GetAnimation() or ""
            if anim == "" and tmpSprite then
                anim = tmpSprite:GetDefaultAnimation() or ""
            end
            tmp:Remove()

            if filename ~= "" then
                sprite:Load(filename, true)
                if anim ~= "" then
                    sprite:Play(anim, true)
                else
                    sprite:Play("Idle", true)
                end
                loaded = true
                Isaac.DebugString("HiddenRoomMarker loaded native DOOR_OUTLINE: " .. filename .. " [" .. anim .. "]")
            end
        end
    end

    if not loaded then
        sprite:Load("gfx/grid/door_01_normaldoor.anm2", true)
        sprite:Play("Closed", true)
    end

    doorOutlineSprite = sprite
    return doorOutlineSprite
end

-- 判断某个已存在房间 adjDesc 是否允许朝向目标格 (tx, ty) 开门
local function doesRoomAllowDoorTo(adjDesc, tx, ty)
    if not adjDesc or not adjDesc.Data or adjDesc.SafeGridIndex < 0 then
        return false
    end
    local offsets = ROOM_SHAPE_DOOR_OFFSETS[adjDesc.Data.Shape]
    if not offsets then
        return false
    end

    local ax = adjDesc.SafeGridIndex % 13
    local ay = math.floor(adjDesc.SafeGridIndex / 13)
    local doorsMask = adjDesc.Data.Doors or 0

    for adjSlot = 0, DoorSlot.NUM_DOOR_SLOTS - 1 do
        local off = offsets[adjSlot + 1]
        if off and (ax + off[1] == tx) and (ay + off[2] == ty) then
            if (doorsMask & (1 << adjSlot)) ~= 0 then
                return true
            end
        end
    end

    return false
end

-- 判断当前房间某门位正前方一格是否被石头/深坑/墙体堵住
local function isDoorEntranceBlocked(room, slot)
    local inward = SLOT_INWARD_OFFSET[slot]
    if not inward then return false end
    local checkPos = room:GetDoorSlotPosition(slot) + inward
    local col = room:GetGridCollisionAtPos(checkPos)
    return col == GridCollisionClass.COLLISION_PIT
        or col == GridCollisionClass.COLLISION_SOLID
        or col == GridCollisionClass.COLLISION_WALL
        or col == GridCollisionClass.COLLISION_WALL_EXCEPT_PLAYER
end

-- 判断空地格 (nx, ny) 按原版规则是否有可能刷出隐藏房/超级隐藏房
local function canEmptyCellBeSecretRoom(level, currentDesc, nx, ny)
    if currentDesc and currentDesc.Data and FORBIDDEN_SECRET_NEIGHBOR_TYPES[currentDesc.Data.Type] then
        return false
    end

    -- 检查 (nx, ny) 四周所有已存在的相邻房间
    for _, dir in ipairs(ORTHOGONAL_DIRS) do
        local ax = nx + dir[1]
        local ay = ny + dir[2]
        if ax >= 0 and ax < 13 and ay >= 0 and ay < 13 then
            local adjDesc = level:GetRoomByIdx(ax + ay * 13)
            if adjDesc and adjDesc.Data then
                -- 原版隐藏房/超隐绝不会与 Boss 房、恶魔/天使房、其他隐藏房等相邻
                if FORBIDDEN_SECRET_NEIGHBOR_TYPES[adjDesc.Data.Type] then
                    return false
                end
                -- 该相邻房间在对应方向必须允许开门（若在另一房间被石头/深坑/窄房布局堵住，则不可能刷隐藏房）
                if not doesRoomAllowDoorTo(adjDesc, nx, ny) then
                    return false
                end
            end
        end
    end

    return true
end

-- 获取当前房间中所有“按原版规则可能相邻隐藏房”的 DoorSlot
local function getPotentialSecretDoorSlots(level, room)
    local foundSlots = {}
    local currentDesc = level:GetCurrentRoomDesc()
    local offsets = ROOM_SHAPE_DOOR_OFFSETS[room:GetRoomShape()]
    local hasGrid = currentDesc and currentDesc.SafeGridIndex >= 0 and offsets ~= nil
    local baseX = hasGrid and (currentDesc.SafeGridIndex % 13) or 0
    local baseY = hasGrid and math.floor(currentDesc.SafeGridIndex / 13) or 0

    for slot = 0, DoorSlot.NUM_DOOR_SLOTS - 1 do
        local door = room:GetDoor(slot)
        if door then
            -- 已有门实体：若是未开启的真实隐藏房/超隐/红隐门，必定显示
            if TARGET_ROOM_TYPES[door.TargetRoomType] and not door:IsOpen() then
                foundSlots[slot] = true
            end
        elseif room:IsDoorSlotAllowed(slot) and hasGrid then
            local offset = offsets[slot + 1]
            if offset then
                local nx = baseX + offset[1]
                local ny = baseY + offset[2]
                if nx >= 0 and nx < 13 and ny >= 0 and ny < 13 then
                    local neighborDesc = level:GetRoomByIdx(nx + ny * 13)
                    if neighborDesc and neighborDesc.Data then
                        -- 相邻格已有房间：仅当它本身就是隐藏房/超隐/红隐（如红房旁边的红色隐藏房）时显示
                        if TARGET_ROOM_TYPES[neighborDesc.Data.Type] then
                            foundSlots[slot] = true
                        end
                    else
                        -- 相邻格为空地：排除当前门前被石头/深坑堵住、以及周围任意相邻房间不允许开门或为 Boss 房的情况
                        if not isDoorEntranceBlocked(room, slot) and canEmptyCellBeSecretRoom(level, currentDesc, nx, ny) then
                            foundSlots[slot] = true
                        end
                    end
                end
            end
        end
    end

    return foundSlots
end

-- 检测右 Alt / 右 Ctrl 输入
function mod:OnUpdate()
    if game:IsPaused() then
        altPressedLastFrame = false
        ctrlPressedLastFrame = false
        return
    end

    local player = Isaac.GetPlayer(0)
    if not player then return end

    -- 右 Alt：切换小地图隐藏房 / 超级隐藏房 / 红色隐藏房显示
    local altPressed = isKeyboardPressed(Keyboard.KEY_RIGHT_ALT)
    if altPressed and not altPressedLastFrame then
        marked = not marked
        mod:MarkHiddenRooms(marked)
    end
    altPressedLastFrame = altPressed

    -- 右 Ctrl：切换墙面蓝色门框显示（按一下开启，再按一下关闭）
    local ctrlPressed = isKeyboardPressed(Keyboard.KEY_RIGHT_CONTROL)
    if ctrlPressed and not ctrlPressedLastFrame then
        doorOutlineEnabled = not doorOutlineEnabled
        if doorOutlineEnabled then
            Isaac.DebugString("Secret Door Outlines Enabled.")
        else
            Isaac.DebugString("Secret Door Outlines Disabled.")
        end
    end
    ctrlPressedLastFrame = ctrlPressed

    -- 开启状态时驱动原版门框动画更新
    if doorOutlineEnabled and doorOutlineSprite then
        doorOutlineSprite:Update()
    end
end

-- 开启右 Ctrl 门框模式时，在当前房间所有可能相邻隐藏房的合法门位渲染蓝色发光门框
function mod:OnRender()
    if game:IsPaused() then return end
    if not doorOutlineEnabled then return end

    local room = game:GetRoom()
    if not room or room:GetFrameCount() < 1 then return end

    local level = game:GetLevel()
    local candidateSlots = getPotentialSecretDoorSlots(level, room)
    if not next(candidateSlots) then return end

    local sprite = ensureOutlineSprite()
    if not sprite then return end

    local isMirror = room:IsMirrorWorld()
    local pulse = 0.7 + 0.3 * math.sin(game:GetFrameCount() * 0.12)
    local blueColor = Color(1, 1, 1, pulse, 0, 0, 0)
    if blueColor.SetColorize then
        -- 将原版该隐魂石/红钥匙门框重着色为高亮发光蓝色
        blueColor:SetColorize(0.2, 0.7, 2.0, 1.0)
    else
        blueColor = Color(0.2, 0.5, 1.0, pulse, 0, 0.15, 0.5)
    end
    sprite.Color = blueColor

    for slot, _ in pairs(candidateSlots) do
        local worldPos = room:GetDoorSlotPosition(slot)
        local screenPos = Isaac.WorldToScreen(worldPos)
        local rot = SLOT_ROTATION[slot] or 0

        if isMirror then
            screenPos = Vector(Isaac.GetScreenWidth() - screenPos.X, screenPos.Y)
            if rot == 90 then
                rot = 270
            elseif rot == 270 then
                rot = 90
            end
        end

        sprite.Rotation = rot
        sprite:Render(screenPos, Vector.Zero, Vector.Zero)
    end
end

-- 切换楼层时重置小地图标记状态（保留右 Ctrl 门框开关状态）
local function onNewLevel()
    marked = false
    addedFlagsByRoom = {}
    altPressedLastFrame = false
    ctrlPressedLastFrame = false
end

-- 新开局 / 读档时重置全部状态
local function onGameStarted()
    marked = false
    doorOutlineEnabled = false
    addedFlagsByRoom = {}
    altPressedLastFrame = false
    ctrlPressedLastFrame = false
    doorOutlineSprite = nil
    outlineSpriteInitialized = false
end

mod:AddCallback(ModCallbacks.MC_POST_UPDATE, mod.OnUpdate)
mod:AddCallback(ModCallbacks.MC_POST_RENDER, mod.OnRender)
mod:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, onNewLevel)
mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onGameStarted)
