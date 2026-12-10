-- Noita Kirja Tracker: notes what killed you, for your group's statistics.
-- Attached to your character by init.lua; changes nothing in the game.
-- init.lua reads the note a moment later and sends it to the site.
-- It also keeps the last hit that said what it was: some fatal hits say nothing
-- (no attacker, no damage type), and with Entangled Worlds going down is noticed
-- apart from the hit; the last hit then tells what happened.
function damage_received(damage, message, entity_thats_responsible, is_fatal, projectile_thats_responsible)
  if not is_fatal and not (type(damage) == "number" and damage > 0) then return end -- healing
  local me = GetUpdatedEntityID()
  local who = entity_thats_responsible or 0
  local killer = ""
  local self_hit = (who ~= 0 and who == me)
  if who ~= 0 and not self_hit then
    if EntityHasTag(who, "player_unit") then
      killer = "#player" -- another player (multiplayer)
    else
      local ok, name = pcall(EntityGetName, who)
      if ok and type(name) == "string" then killer = name end
    end
  end
  local msg = tostring(message or "")
  local hit = table.concat({ killer, msg, self_hit and "1" or "0" }, "\t")
  if killer ~= "" or msg ~= "" then GlobalsSetValue("noita_kirja_lasthit", hit .. "\t" .. tostring(GameGetFrameNum())) end
  if not is_fatal then return end
  local x, y = EntityGetTransform(me)
  GlobalsSetValue("noita_kirja_death", table.concat({
    hit, tostring(math.floor((x or 0) + 0.5)), tostring(math.floor((y or 0) + 0.5)),
  }, "\t"))
end
