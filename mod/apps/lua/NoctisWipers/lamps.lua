-- Some cars have a tail light strip that its author made orange. It becomes red here, on this screen only: the texture that
-- colours the lamp is replaced while the game runs, no car file is touched. Works on every car of that kind in the session.
local LAMPS = {
  nohesi_realistic_lamborghini_urus_chris = 'EXT_TL_DRL',
  nohesi_lamborghini_urus_chris = 'EXT_TL_DRL',
  nohesi_realistic_lamborghini_huracan_stj = 'EXT_TL_DRL',
  nohesi_lamborghini_huracan_stj = 'EXT_TL_DRL',
}
local RED = rgbm(1, 0.05, 0.01, 1)
local done, wait = {}, 0

return function (dt)
  wait = wait - dt
  if wait > 0 then return end
  wait = 2
  for i = 0, ac.getSim().carsCount - 1 do
    local id = ac.getCarID(i)
    if done[i] ~= id then -- online somebody else may take the place with another car
      local lamp = id and LAMPS[id]
      if not lamp then done[i] = id
      else
        local meshes = ac.findNodes('carRoot:' .. i):findMeshes(lamp)
        if #meshes > 0 then
          meshes:ensureUniqueMaterials():setMaterialTexture('txDiffuse', RED)
          done[i] = id
        end
      end
    end
  end
end
