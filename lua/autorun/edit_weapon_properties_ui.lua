if SERVER then
    AddCSLuaFile()
    util.AddNetworkString("WeaponPropertyEditor_OpenUI")
    util.AddNetworkString("WeaponPropertyEditor_Update")
    util.AddNetworkString("WeaponPropertyEditor_Loadout")

    if not _G.WeaponPropertyEditorModifiedWeapons then
        _G.WeaponPropertyEditorModifiedWeapons = {}
    end

    net.Receive("WeaponPropertyEditor_Update", function(len, ply)
        if not IsValid(ply) then return end
        local class = net.ReadString()
        local slot = net.ReadUInt(3)
        local slotPos = net.ReadUInt(8)
        local enabled = net.ReadBool()
        local shouldBeRemoved = net.ReadBool()
        if not class then return end
        local weaponProperties = weapons.GetStored(class) // make sure the client's not sending gibberish.
        if not weaponProperties then return end
        if shouldBeRemoved then
            _G.WeaponPropertyEditorModifiedWeapons[ply][class] = nil
        else
            _G.WeaponPropertyEditorModifiedWeapons[ply][class] = { Slot = slot, SlotPos = slotPos, Enabled = enabled }
        end
        if table.Count(_G.WeaponPropertyEditorModifiedWeapons[ply]) == 0 then
            ply:RemovePData("modifiedWeaponProperties")
        else
            ply:SetPData("modifiedWeaponProperties", util.TableToJSON(_G.WeaponPropertyEditorModifiedWeapons[ply]))
        end
        if enabled == false then
            ply:StripWeapon(class)
        end
        net.Start("WeaponPropertyEditor_Loadout")
        net.WriteTable(_G.WeaponPropertyEditorModifiedWeapons[ply])
        net.WriteBool(true)
        net.Send(ply)
    end)

    hook.Add("PlayerInitialSpawn", "WeaponPropertyEditor_PlayerInitialSpawn", function(ply)
        _G.WeaponPropertyEditorModifiedWeapons[ply] = util.JSONToTable(ply:GetPData("modifiedWeaponProperties", ""))
        if not _G.WeaponPropertyEditorModifiedWeapons[ply] then
            _G.WeaponPropertyEditorModifiedWeapons[ply] = {}
        end
        local modifiedWeaponCount = table.Count(_G.WeaponPropertyEditorModifiedWeapons[ply])

        if modifiedWeaponCount > 0 then
            ply:ChatPrint("You have " .. modifiedWeaponCount .. " modified weapons. Type !weaponproperties to change them.")
        end
    end)

    hook.Add("PlayerLoadout", "WeaponPropertyEditor_PlayerLoadout", function(ply)
        if not IsValid(ply) then return end
        if not _G.WeaponPropertyEditorModifiedWeapons[ply] then return end
        net.Start("WeaponPropertyEditor_Loadout")
        net.WriteTable(_G.WeaponPropertyEditorModifiedWeapons[ply])
        net.WriteBool(false)
        net.Send(ply)
    end)

    hook.Add("WeaponEquip", "WeaponPropertyEditor_WeaponEquip", function(wep, ply)
        if not IsValid(ply) or not wep or not _G.WeaponPropertyEditorModifiedWeapons[ply] or table.IsEmpty(_G.WeaponPropertyEditorModifiedWeapons[ply]) then return end
        timer.Simple(0.25, function() // Slight delay so the weapons are actually added to the player by the time they're removed.
            if not IsValid(ply) or not wep then return end
            local wepClass = wep:GetClass()
            if _G.WeaponPropertyEditorModifiedWeapons[ply][wepClass] and _G.WeaponPropertyEditorModifiedWeapons[ply][wepClass].Enabled == false then
                ply:StripWeapon(wepClass)
            end
        end)
    end)

    hook.Add("PlayerSay", "WeaponPropertyEditor_PlayerSay", function(ply, text)
        if string.lower(text) == "!weaponproperties" then
            net.Start("WeaponPropertyEditor_OpenUI")
            net.Send(ply)
            return ""
        end
    end)

    hook.Add("PlayerDisconnected", "WeaponPropertyEditor_PlayerDisconnected", function(ply)
        _G.WeaponPropertyEditorModifiedWeapons[ply] = nil
    end)
else
    if not _G.WeaponPropertyEditorOriginalWeapons then
        _G.WeaponPropertyEditorOriginalWeapons = {}
    end
    local modifiedWeapons = {}
    local playerClosedFrame = true

    local function OpenWeaponEditorUI()
        local frame = vgui.Create("DFrame")
        frame:SetTitle("Weapon Property Editor")
        frame:SetSize(500, 510)
        frame:Center()
        frame:MakePopup()

        local notice = vgui.Create("DLabel", frame)
        notice:SetText("Note: You must respawn to re-enable items and to change slot ordering.")
        notice:SetFont("DermaDefaultBold")
        notice:SetTextColor(Color(200, 20, 20))
        notice:SizeToContents()
        notice:SetPos(10, frame:GetTall() - notice:GetTall() - 5)
        notice:SetZPos(100)

        local weaponList = vgui.Create("DListView", frame)
        weaponList:Dock(FILL)
        weaponList:DockMargin(0, 0, 0, 15)
        weaponList:SetMultiSelect(false)
        weaponCol = weaponList:AddColumn("Weapon")
        local slotCol = weaponList:AddColumn("Slot")
        slotCol:SetFixedWidth(85)
        local slotPosCol = weaponList:AddColumn("Slot Position")
        slotPosCol:SetFixedWidth(85)
        local enabledCol = weaponList:AddColumn("Enabled")
        enabledCol:SetFixedWidth(50)

        local function addNewEntry(class, modified, enabled)
            local wep = weapons.GetStored(class)
            if not wep then return end

            local slot = wep.Slot
            if slot == nil or not isnumber(slot) then // Fix for misconfigured weapons
                wep.Slot = 0
                slot = 0
            end
            local slotPos = wep.SlotPos
            if slotPos == nil or not isnumber(slotPos) then  // Fix for misconfigured weapons
                wep.SlotPos = 128
                slotPos = 128
            end
            local newLine = weaponList:AddLine(wep.PrintName, slot + 1, slotPos + 1, enabled == false and "No" or "Yes")
            if modified then
                function newLine:PaintOver(width, height)
                    surface.SetDrawColor(0, 255, 0, 50)
                    surface.DrawRect(0, 0, width, height)
                    surface.SetDrawColor(0, 255, 0)
                    surface.DrawOutlinedRect(0, 0, width, height, 1)
                end
            end

            newLine.class = class
            newLine.OnCursorEntered = function()
                newLine:SetCursor("hand")
            end
            newLine.OnCursorExited = function()
                newLine:SetCursor("arrow")
            end
        end

        for class, data in pairs(modifiedWeapons) do
            addNewEntry(class, true, data.Enabled)
        end

        for _, wep in ipairs(LocalPlayer():GetWeapons()) do
            local class = wep:GetClass()
            if not modifiedWeapons[class] then
                addNewEntry(class, false, true)
            end
        end

        weaponList.OnRowSelected = function(lst, index, pnl)
            frame:Close()
            local selectedClass = pnl.class
            local data = modifiedWeapons[selectedClass] or {}
            local weaponProperties = weapons.GetStored(selectedClass)
            local defaultWeaponProperties = _G.WeaponPropertyEditorOriginalWeapons[selectedClass] or weaponProperties
            if not weaponProperties then return end

            local editorFrame = vgui.Create("DFrame")
            editorFrame:SetTitle("Editing Properties of " .. language.GetPhrase(weaponProperties.PrintName))
            editorFrame:SetSize(400, 300)
            editorFrame:Center()
            editorFrame:MakePopup()
            editorFrame.OnClose = function()
                if playerClosedFrame then
                    OpenWeaponEditorUI()
                end
                playerClosedFrame = true
            end

            local slotLabel = vgui.Create("DLabel", editorFrame)
            slotLabel:SetText("Slot:")
            slotLabel:SetPos(20, 40)

            local slotEntry = vgui.Create("DNumberWang", editorFrame)
            slotEntry:SetPos(100, 40)
            slotEntry:SetMin(1)
            slotEntry:SetMax(6)
            slotEntry:SetValue(weaponProperties.Slot + 1)

            local slotPosLabel = vgui.Create("DLabel", editorFrame)
            slotPosLabel:SetText("Slot Position:")
            slotPosLabel:SetPos(20, 80)

            local slotPosEntry = vgui.Create("DNumberWang", editorFrame)
            slotPosEntry:SetPos(100, 80)
            slotPosEntry:SetMin(1)
            slotPosEntry:SetMax(129)
            slotPosEntry:SetValue(weaponProperties.SlotPos + 1)

            local enabledLabel = vgui.Create("DLabel", editorFrame)
            enabledLabel:SetText("Enabled:")
            enabledLabel:SetPos(20, 120)

            local enabledCheckbox = vgui.Create("DCheckBoxLabel", editorFrame)
            enabledCheckbox:SetPos(100, 120)
            enabledCheckbox:SetText("")
            enabledCheckbox:SetValue(data.Enabled == false and 0 or 1)

            local modelPanel = vgui.Create("DModelPanel", editorFrame)
            modelPanel:SetSize(150, 150)
            modelPanel:SetPos(200, 40)
            modelPanel:SetCamPos(Vector(15, 15, 15))
            modelPanel:SetLookAt(Vector(0, 0, 0))
            modelPanel:SetModel(weaponProperties["WorldModel"] or "")

            local setDefaultsButton = vgui.Create("DButton", editorFrame)
            setDefaultsButton:SetText("Set Defaults")
            setDefaultsButton:SetPos(20, 200)
            setDefaultsButton:SetSize(360, 30)
            setDefaultsButton.DoClick = function()
                slotEntry:SetValue(defaultWeaponProperties.Slot + 1)
                slotPosEntry:SetValue(defaultWeaponProperties.SlotPos + 1)
                enabledCheckbox:SetValue(true)
            end

            local saveButton = vgui.Create("DButton", editorFrame)
            saveButton:SetText("Save")
            saveButton:SetPos(20, 250)
            saveButton:SetSize(360, 30)
            saveButton.DoClick = function()
                if slotEntry:GetValue() > 6 then
                    slotEntry:SetValue(6)
                elseif slotEntry:GetValue() < 1 then
                    slotEntry:SetValue(1)
                end
                if slotPosEntry:GetValue() > 129 then
                    slotPosEntry:SetValue(129)
                elseif slotPosEntry:GetValue() < 1 then
                    slotPosEntry:SetValue(1)
                end
                net.Start("WeaponPropertyEditor_Update")
                net.WriteString(selectedClass)
                net.WriteUInt(slotEntry:GetValue() - 1, 3)
                net.WriteUInt(slotPosEntry:GetValue() - 1, 8)
                net.WriteBool(enabledCheckbox:GetChecked())
                net.WriteBool(slotEntry:GetValue() - 1 == defaultWeaponProperties.Slot and slotPosEntry:GetValue() - 1 == defaultWeaponProperties.SlotPos and enabledCheckbox:GetChecked())
                net.SendToServer()
                if not _G.WeaponPropertyEditorOriginalWeapons[selectedClass] then
                    _G.WeaponPropertyEditorOriginalWeapons[selectedClass] = table.Copy(weaponProperties)
                end
                weaponProperties.Slot = slotEntry:GetValue() - 1
                weaponProperties.SlotPos = slotPosEntry:GetValue() - 1
                playerClosedFrame = false
                editorFrame:Close()
            end
        end
    end

    net.Receive("WeaponPropertyEditor_Loadout", function()
        modifiedWeapons = net.ReadTable()
        local reopenUI = net.ReadBool()
        for key, data in pairs(modifiedWeapons) do
            local wep = weapons.GetStored(key)
            if wep then
                if not _G.WeaponPropertyEditorOriginalWeapons[key] then
                    _G.WeaponPropertyEditorOriginalWeapons[key] = table.Copy(wep)
                    if _G.WeaponPropertyEditorOriginalWeapons[key].Slot == nil or not isnumber(_G.WeaponPropertyEditorOriginalWeapons[key].Slot) then // Fix for misconfigured weapons
                        _G.WeaponPropertyEditorOriginalWeapons[key].Slot = 0
                    end
                    if _G.WeaponPropertyEditorOriginalWeapons[key].SlotPos == nil or not isnumber(_G.WeaponPropertyEditorOriginalWeapons[key].SlotPos) then // Fix for misconfigured weapons
                        _G.WeaponPropertyEditorOriginalWeapons[key].SlotPos = 128
                    end
                end
                wep.Slot = data.Slot
                wep.SlotPos = data.SlotPos
            end
        end
        if reopenUI then
            OpenWeaponEditorUI()
        end
    end)

    net.Receive("WeaponPropertyEditor_OpenUI", function()
        OpenWeaponEditorUI()
    end)

    concommand.Add("open_weapon_property_editor", OpenWeaponEditorUI)
end
