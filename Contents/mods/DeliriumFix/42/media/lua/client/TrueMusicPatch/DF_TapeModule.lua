-- Delirium-Fix: "Cassette" section of the vanilla radio window
-- (client/RadioCom/ISRadioWindow.lua), right under the vanilla Media (CD)
-- section. Shown for devices that take a tape (DF_Tape.lua: T.isCapable) and
-- for any device that still holds one, so a tape left in a car whose radio was
-- swapped can be taken out. Buttons: Play/Stop and Insert/Eject; a cassette can
-- also be dragged onto the slot, right click on the slot ejects (vanilla slot).

if isServer() then return end

require "RadioCom/RadioWindowModules/RWMPanel"
require "RadioCom/ISRadioWindow"
require "TrueMusicPatch/DF_Tape"
require "TrueMusicPatch/DF_TapeAction"

local T = DelFixTape

local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local BUTTON_HGT = FONT_HGT_SMALL + 6
local UI_BORDER_SPACING = 10

-- The LCD font has only ASCII (client/ISUI/ISLcdBar.lua, other characters
-- show as blanks; vanilla RU strings for it are typed in Latin look-alikes).
-- Cyrillic names (our own cassettes) are transliterated. Kahlua strings are
-- Java strings, sub(i, i) is one character.
local TRANSLIT = {
    ["а"] = "a", ["б"] = "b", ["в"] = "v", ["г"] = "g", ["ґ"] = "g", ["д"] = "d",
    ["е"] = "e", ["ё"] = "e", ["є"] = "ye", ["ж"] = "zh", ["з"] = "z", ["и"] = "i",
    ["і"] = "i", ["ї"] = "yi", ["й"] = "y", ["к"] = "k", ["л"] = "l", ["м"] = "m",
    ["н"] = "n", ["о"] = "o", ["п"] = "p", ["р"] = "r", ["с"] = "s", ["т"] = "t",
    ["у"] = "u", ["ф"] = "f", ["х"] = "kh", ["ц"] = "ts", ["ч"] = "ch", ["ш"] = "sh",
    ["щ"] = "shch", ["ъ"] = "", ["ы"] = "y", ["ь"] = "", ["э"] = "e", ["ю"] = "yu",
    ["я"] = "ya", ["«"] = "\"", ["»"] = "\"", ["—"] = "-", ["–"] = "-",
}

local function lcdText(s)
    local out = {}
    for i = 1, #s do
        local c = s:sub(i, i)
        out[#out + 1] = TRANSLIT[string.lower(c)] or c
    end
    return table.concat(out)
end

DFRWMTape = RWMPanel:derive("DFRWMTape")

function DFRWMTape:initialise()
    ISPanel.initialise(self)
end

function DFRWMTape:createChildren()
    local y = UI_BORDER_SPACING + 1
    local charWidth = math.floor((self:getWidth() - UI_BORDER_SPACING * 2 - 2) / ISLcdBar.charW)
    local lcdw = charWidth * ISLcdBar.charW
    local x = ((self:getWidth() / 2) - (lcdw / 2)) - 2

    self.lcd = ISLcdBar:new(x, y, charWidth)
    self.lcd:initialise()
    self.lcd:setTextMode(false)
    self.lcd.ledColor = { r = 0.764, g = 0.560, b = 0.172, a = 1.0 }
    self.lcd.ledTextColor = { r = 0.2, g = 0.110, b = 0.039, a = 1.0 }
    self:addChild(self.lcd)

    y = self.lcd:getY() + self.lcd:getHeight() + UI_BORDER_SPACING
    self.slot = ISItemDropBox:new(UI_BORDER_SPACING + 1, y, BUTTON_HGT, BUTTON_HGT, false, self,
        DFRWMTape.onDropTapes, DFRWMTape.eject, DFRWMTape.verifyItem, nil)
    self.slot:initialise()
    self.slot:setBackDropTex(self.tapeTex, 0.4, 1, 1, 1)
    self.slot:setDoBackDropTex(true)
    self.slot:setToolTip(true, getText("IGUI_DelFix_TapeDrag"))
    self:addChild(self.slot)

    local bx = self.slot:getRight() + UI_BORDER_SPACING
    local bw = math.floor((self.width - bx - UI_BORDER_SPACING * 2 - 1) / 2)
    self.playButton = ISButton:new(bx, y, bw, BUTTON_HGT, self.textPlay, self, DFRWMTape.togglePlay)
    self.playButton:initialise()
    self:styleButton(self.playButton)
    self:addChild(self.playButton)

    self.slotButton = ISButton:new(self.playButton:getRight() + UI_BORDER_SPACING, y, bw, BUTTON_HGT,
        self.textInsert, self, DFRWMTape.onSlotButton)
    self.slotButton:initialise()
    self:styleButton(self.slotButton)
    self:addChild(self.slotButton)

    y = self.playButton:getY() + self.playButton:getHeight() + UI_BORDER_SPACING + 1
    self:setHeight(y)
end

function DFRWMTape:styleButton(button)
    button.backgroundColor = { r = 0, g = 0, b = 0, a = 0.0 }
    button.backgroundColorMouseOver = { r = 1.0, g = 1.0, b = 1.0, a = 0.1 }
    button.borderColor = { r = 1.0, g = 1.0, b = 1.0, a = 0.3 }
end

function DFRWMTape:readFromObject(player, device, deviceData, deviceType)
    local tape = T.readState(deviceType, device)
    self.capable = T.isCapable(deviceType, device)
    if not self.capable and not tape then return false end
    self.shownTape = -1
    local read = RWMPanel.readFromObject(self, player, device, deviceData, deviceType)
    if self.player then
        self.slot.mouseEnabled = not JoypadState.players[self.player:getPlayerNum() + 1]
    end
    return read
end

function DFRWMTape:verifyItem(item)
    if not self.capable or not T.isCassette(item) then return false end
    return T.readState(self.deviceType, self.device) == nil
end

function DFRWMTape:queue(command, arg)
    if not self:doWalkTo() then return end
    ISTimedActionQueue.add(DFTapeAction:new(self.player, self.deviceType, self.device, command, arg))
end

function DFRWMTape:insert(item)
    if not item then return end
    if item:getWorldItem() and not luautils.walkAdj(self.player, item:getWorldItem():getSquare(), true) then
        return
    end
    ISInventoryPaneContextMenu.transferIfNeeded(self.player, item)
    self:queue("insert", item)
end

function DFRWMTape:eject()
    if T.readState(self.deviceType, self.device) then self:queue("eject") end
end

function DFRWMTape:togglePlay()
    local tape, on = T.readState(self.deviceType, self.device)
    if tape then self:queue("play", not on) end
end

-- Drag and drop (several cassettes dragged: pick one from a menu).
function DFRWMTape:onDropTapes(items)
    if #items == 1 then
        self:insert(items[1])
        return
    end
    self:chooseTape(items)
end

function DFRWMTape:cassettesInInventory()
    local list = self.player:getInventory():getAllEvalRecurse(function(item)
        return T.isCassette(item)
    end, ArrayList.new())
    local out, seen = {}, {}
    for i = 0, list:size() - 1 do
        local item = list:get(i)
        local t = item:getFullType()
        if not seen[t] then
            seen[t] = true
            out[#out + 1] = item
        end
    end
    table.sort(out, function(a, b) return a:getDisplayName() < b:getDisplayName() end)
    return out
end

function DFRWMTape:chooseTape(items)
    local playerNum = self.player:getPlayerNum()
    local context = ISContextMenu.get(playerNum, self:getAbsoluteX() + self.slotButton:getX(),
        self:getAbsoluteY() + self.slotButton:getBottom())
    for _, item in ipairs(items) do
        local option = context:addOption(item:getDisplayName(), self, DFRWMTape.insert, item)
        option.itemForTexture = item
    end
    context.mouseOver = 1
    if JoypadState.players[playerNum + 1] then
        context.origin = JoypadState.players[playerNum + 1].focus
        setJoypadFocus(playerNum, context)
    end
end

function DFRWMTape:onSlotButton()
    if T.readState(self.deviceType, self.device) then
        self:eject()
        return
    end
    local items = self:cassettesInInventory()
    if #items == 0 then return end
    if #items == 1 then
        self:insert(items[1])
    else
        self:chooseTape(items)
    end
end

function DFRWMTape:update()
    ISPanel.update(self)
    if not (self.player and self.device and self.deviceData) then return end

    local tape, on = T.readState(self.deviceType, self.device)
    local powered = self.deviceData:getIsTurnedOn()
    self.lcd:toggleOn(powered)

    self.playButton:setTitle(on and self.textStop or self.textPlay)
    self.playButton:setEnable(tape ~= nil and self.capable and (on or powered))

    if tape then
        self.slotButton:setTitle(self.textEject)
        self.slotButton:setEnable(true)
        self.slot:setStoredItemFake(self.tapeTex)
    else
        self.slotButton:setTitle(self.textInsert)
        self.slotButton:setEnable(self.capable)
        self.slot:setStoredItemFake(nil)
    end

    local key = tostring(tape) .. (on and powered and "+" or "-")
    if key ~= self.shownTape then
        self.shownTape = key
        if not tape then
            self.lcd:setText(lcdText(self.textNoTape))
            self.lcd:setDoScroll(false)
        elseif on and powered then
            self.lcd:setText(lcdText(T.tapeName(tape)) .. " *** ")
            self.lcd:setDoScroll(true)
        else
            self.lcd:setText(lcdText(T.tapeName(tape) .. " " .. self.textIdle) .. " *** ")
            self.lcd:setDoScroll(true)
        end    end
end

function DFRWMTape:onJoypadDown(button)
    if button == Joypad.AButton then
        self:togglePlay()
    elseif button == Joypad.BButton then
        self:onSlotButton()
    end
end

function DFRWMTape:getAPrompt()
    local tape, on = T.readState(self.deviceType, self.device)
    if not tape then return nil end
    return on and self.textStop or self.textPlay
end

function DFRWMTape:getBPrompt()
    if T.readState(self.deviceType, self.device) then return self.textEject end
    if self.capable then return self.textInsert end
    return nil
end

function DFRWMTape:new(x, y, width, height)
    local o = RWMPanel.new(self, x, y, width, height)
    o.tapeTex = getTexture("Item_TCTape1") or getTexture("Item_Cassette3")
    o.shownTape = -1
    o.textPlay = getText("IGUI_media_play")
    o.textStop = getText("IGUI_media_stop")
    o.textIdle = getText("IGUI_media_idle")
    o.textInsert = getText("IGUI_DelFix_TapeInsert")
    o.textEject = getText("IGUI_DelFix_TapeEject")
    o.textNoTape = getText("IGUI_DelFix_TapeNone")
    return o
end

-- Put the section right after the vanilla Media one.
local originalCreateChildren = ISRadioWindow.createChildren
function ISRadioWindow:createChildren()
    originalCreateChildren(self)
    self:addModule(DFRWMTape:new(0, 0, self.width, 0), getText("IGUI_DelFix_Tape"), true)
    local mine = table.remove(self.modules)
    local at = #self.modules + 1
    local mediaTitle = getText("IGUI_RadioMedia")
    for i = 1, #self.modules do
        if self.modules[i].element.titleText == mediaTitle then
            at = i + 1
            break
        end
    end
    table.insert(self.modules, at, mine)
end
