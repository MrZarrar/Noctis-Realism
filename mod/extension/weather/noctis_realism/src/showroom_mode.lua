--[[
  Very simple and static weather for CSP showroom.
]]

ac.setMoonEclipse(false)
ac.setManualCloudsInvalidation(true)
ac.setSkyUseV2(true)
ac.setCloudArcMultiplier(1)
ac.setFogAlgorithm(ac.FogAlgorithm.New)
ac.fixSkyColorCalculateResult(true)
ac.fixSkyColorCalculateOrder(true)
ac.fixSkyV2Fog(true)
ac.fixCloudsV2Fog(true)
ac.setLambertGamma(1 / 2.2)
ac.setCloudShadowMaps(true)

-- Basic neutral blue sky
ac.setSkyV2MieKCoefficient(ac.SkyRegion.All, vec3(0.686, 0.678, 0.666))
ac.setSkyV2NumMolecules(ac.SkyRegion.All, 2.542e25)
ac.setSkyV2MieCoefficient(ac.SkyRegion.All, 0.005)
ac.setSkyV2Primaries(ac.SkyRegion.All, vec3(6.8e-7, 5.5e-7, 4.5e-7))
ac.setSkyV2Turbidity(ac.SkyRegion.All, 2.0)
ac.setSkyV2Rayleigh(ac.SkyRegion.All, 1)
ac.setSkyV2MieDirectionalG(ac.SkyRegion.All, 0.8)
ac.setSkyV2RefractiveIndex(ac.SkyRegion.All, 1.0003)
ac.setSkyV2DepolarizationFactor(ac.SkyRegion.All, 0.035)
ac.setSkyV2MieV(ac.SkyRegion.All, 3.96)
ac.setSkyV2RayleighZenithLength(ac.SkyRegion.All, 8400)
ac.setSkyV2MieZenithLength(ac.SkyRegion.All, 1.25e3)
ac.setSkyV2SunIntensityFactor(ac.SkyRegion.All, 1000.0)
ac.setSkyV2SunIntensityFalloffSteepness(ac.SkyRegion.All, 1.5)

ac.setSkyV2BackgroundLight(ac.SkyRegion.All, 0.0)
ac.setSkyV2Luminance(ac.SkyRegion.All, 0.3)
ac.setSkyV2SunShapeMult(ac.SkyRegion.All, 10)
ac.setSkyV2SunSaturation(ac.SkyRegion.All, 0.9)
ac.setSkyV2Saturation(ac.SkyRegion.All, 1)
ac.setSkyV2Gamma(ac.SkyRegion.All, 2.5)
ac.setSkyBrightnessMult(1)
ac.setSkyV2YOffset(ac.SkyRegion.All, 0.1)
ac.setSkyV2YScale(ac.SkyRegion.All, 0.9)

if ac.getTrackID() == '../showroom/at_previews' then
  ac.setSkyV2Saturation(ac.SkyRegion.All, 0.5)
end

-- Disable fog
ac.setFogColor(rgb())
ac.setFogExponent(1)
ac.setFogDensity(0)
ac.setFogDistance(100)
ac.setFogHeight(0)
ac.setSkyFogMultiplier(0)
ac.setHorizonFogMultiplier(0, 1, 1)
ac.setFogBlend(0)
ac.setFogBacklitExponent(1)
ac.setFogBacklitMultiplier(0)

-- Ambient light
ac.setAmbientColor(rgb(3, 3, 3))
ac.setWeatherFakeShadowOpacity(1)
ac.setWeatherFakeShadowConcentration(0)
ac.adjustTrackVAO(0.6, 0, 1)
ac.adjustDynamicAOSamples(0.2, 0, 1)

-- Directional light
ac.setLightColor(rgb(3, 3, 3))
ac.setLightDirection(vec3(0, 1, 0))
ac.setSpecularColor(rgb(1, 1, 1))
ac.setSunSpecularMultiplier(1)
ac.setGodraysCustomColor(rgb(0, 0, 0))
ac.setGodraysCustomDirection(vec3(0, 1, 0))
ac.setShadows(ac.ShadowsState.On)

-- Extra tweaks
ac.setBrightnessMult(1)
ac.setOverallSkyBrightnessMult(1)
ac.setWeatherLightsMultiplier(1)
ac.setTrueEmissiveMultiplier(1)
ac.setGlowBrightness(1)
ac.setEmissiveMultiplier(1)
ac.setWeatherTrackLightsMultiplierThreshold(0)
ac.setReflectionEmissiveBoost(1)
ac.setReflectionsBrightness(1)

UseGammaFix = false
GammaFixBrightnessOffset = 1
