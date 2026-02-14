local frame = CreateFrame("Frame", "SteakDebuffUptimeAnchor", UIParent)

frame:SetSize(200, 20)
frame:SetPoint("CENTER", -300, 0)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", frame.StopMovingOrSizing)

local bars = {}
local combatStartTime = 0
local inCombat = false
local BAR_WIDTH, BAR_HEIGHT = 200, 20
local SPACING = 2

local ignoreSpells = {
	"Earth and Moon",
	"Typhoon",
	"Sample Satisfaction",
}

local function IgnoreSpell(spellID)
	local ignore = false
	
	if not IsSpellKnown(spellID) then return ignore end
	
	for _, spell in ipairs(ignoreSpells) do
		if spell == GetSpellInfo(spellID) then
			ignore = true
		end
	end
	
	return ignore
end

local function CreateUptimeBar(spellID)
	local bar = CreateFrame("Frame", nil, frame)
	bar:SetSize(BAR_WIDTH, BAR_HEIGHT)
    
	local b = CreateFrame("StatusBar", nil, bar)
	b:SetAllPoints()
	b:SetStatusBarTexture("Interface\\TargetingFrame\\UI-TargetingFrame-BarFill")
	b:SetStatusBarColor(0.3, 0.7, 1)
	b:SetMinMaxValues(0, 100)

	local icon = bar:CreateTexture(nil, "OVERLAY")
	icon:SetSize(BAR_HEIGHT, BAR_HEIGHT)
	icon:SetPoint("RIGHT", bar, "LEFT", 0, 0)
	local _, _, tex = GetSpellInfo(spellID)
	icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
	
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetTexture(0, 0, 0, 0.5)
    
	local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	t:SetPoint("LEFT", 5, 0)
    
	local p = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	p:SetPoint("RIGHT", -5, 0)
    
	bar.bar = b
	bar.nameText = t
	bar.pctText = p
	bar.timers = {}
	bar.spellID = spellID

	return bar
end

local function ClearAuraTimers(self)
	self.timers = {}
end

local function StartAuraTimer(self, guid)
	self.timers[guid] = self.timers[guid] or {}
	local startTime = GetTime()

	if not inCombat then
		inCombat = true
		combatStartTime = startTime
	end

	local last = self.timers[guid][#self.timers[guid]]
	if not last or last.stopTime then
		table.insert(self.timers[guid], { startTime = startTime })
	end
end

local function StopAuraTimer(self, guid)
	if self.timers[guid] and #self.timers[guid] > 0 then
		local last = self.timers[guid][#self.timers[guid]]
		if last and not last.stopTime then
			last.stopTime = GetTime()
		end
	end
end

local function AuraTotalTime(self)
	local now = GetTime()
	local intervals = {}

	for guid, sessions in pairs(self.timers) do
		for _, timer in ipairs(sessions) do
			local startTime = timer.startTime
			local stopTime  = timer.stopTime or now

			--[[
			if startTime < combatStartTime then
				combatStartTime = startTime
				--print(startTime, combatStartTime, combatStartTime - startTime)
			end
			]]
			
			table.insert(intervals, { startTime, stopTime })
		end
	end

	if #intervals == 0 then
		return 0
	end

	table.sort(intervals, function(a, b)
		return a[1] < b[1]
	end)

	local merged = {}
	local current = intervals[1]

	for i = 2, #intervals do
		local nextInt = intervals[i]

		if nextInt[1] <= current[2] then
			current[2] = math.max(current[2], nextInt[2])
		else
			table.insert(merged, current)
			current = nextInt
		end
	end

	table.insert(merged, current)

	local total = 0
	
	for _, int in ipairs(merged) do
		local startTime = math.max(int[1], combatStartTime)
		local stopTime  = math.min(int[2], now)

		if stopTime > startTime then
			total = total + (stopTime - startTime)
		end

		--total = total + (int[2] - int[1])
	end

	return total
end

local function UpdateBarPositions()
	local i = 0

	for _, self in pairs(bars) do
		if self:IsShown() then
			self:ClearAllPoints()
			self:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -i * (BAR_HEIGHT + SPACING))
			i = i + 1
		end
	end
end

local function CombatStart()
	if not inCombat then
		combatStartTime = GetTime()
		inCombat = true
		
		for _, bar in pairs(bars) do
			ClearAuraTimer(bar)
			bar:Hide()
		end
	end
end

local function CombatStop()
	inCombat = false
	local totalElapsed = GetTime() - combatStartTime
        
	for _, bar in pairs(bars) do
		ClearAuraTimers(bar)
	end
end

function frame:PLAYER_REGEN_DISABLED()
	CombatStart()
end

function frame:PLAYER_REGEN_ENABLED()
	CombatStop()
end

function frame:COMBAT_LOG_EVENT_UNFILTERED(timestamp, event, sourceGUID, sourceName, sourceFlags, destGUID, destName, destFlags, spellID, spellName, spellSchool, auraType)
	local isMine = bit.band(sourceFlags, COMBATLOG_OBJECT_AFFILIATION_MINE) > 0
	local isRaid = bit.band(sourceFlags, COMBATLOG_OBJECT_AFFILIATION_RAID) > 0
	local isParty = bit.band(sourceFlags, COMBATLOG_OBJECT_AFFILIATION_PARTY) > 0
	local isHostile = bit.band(destFlags, COMBATLOG_OBJECT_REACTION_HOSTILE) > 0
	local isNeutral = bit.band(destFlags, COMBATLOG_OBJECT_REACTION_NEUTRAL) > 0

	if ( isMine or isRaid or isParty ) and ( isHostile or isNeutral ) and not inCombat then CombatStart() end
	
	if isMine and auraType == "DEBUFF" and not IgnoreSpell(spellID) then
		if event == "SPELL_AURA_APPLIED" or event == "SPELL_AURA_REFRESH" then
			if not bars[spellID] then
				bars[spellID] = CreateUptimeBar(spellID)
			end
                
			local bar = bars[spellID]
			bar:Show()
			bar.nameText:SetText(spellName)
                
			StartAuraTimer(bar, destGUID)
		elseif event == "SPELL_AURA_REMOVED" then
			local bar = bars[spellID]
			
			if bar then StopAuraTimer(bar, destGUID) end
		end
			
		UpdateBarPositions()
	end
end

local function OnEvent(self, event, ...)
	if self[event] then
		self[event](self, ...)
	else
		print("|cffff8040[SteakDebuffUptime]:|r unhandled event (|cff00ff00"..event.."|r)")
	end
end

local function OnUpdate(self, elapsed)
	if not inCombat or combatStartTime == 0 then return end
    
	local totalElapsed = GetTime() - combatStartTime
	if totalElapsed <= 0 then return end

	if not InCombatLockdown() and totalElapsed >= 20 then
		-- False start on combat.  If combat started 20 seconds ago and we still aren't in combat then combat didn't really start.
		inCombat = false
		combatStartTime = nil
		return
	end

	for _, bar in pairs(bars) do
		if bar:IsShown() then
			local uptime = AuraTotalTime(bar)
			local pct = (uptime / totalElapsed) * 100

			bar.bar:SetValue(pct)
			bar.pctText:SetText(string.format("%.1f%%", pct))
		end
	end
end

frame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")

frame:SetScript("OnEvent", OnEvent)
frame:SetScript("OnUpdate", OnUpdate)
