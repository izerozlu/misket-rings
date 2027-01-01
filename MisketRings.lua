-- MisketRings: companion addon for OPie.
-- It fills multiple OPie rings:
--   "Food & Drink": the best plain food in your bags, the best plain drink,
--     and a nested ring of every buff food ("Well Fed" style) in your bags.
--   "Camping": every campfire kit and camp feature found in your bags, for
--     the WoW Forever camping system.
-- "Best" uses the same priority lists as the AutoPotion addon (its Forever
-- client lists, copied below). Bind a key to each ring in the OPie settings
-- (Options > AddOns > OPie > Ring Bindings). OPie handles opening the ring,
-- picking a slice, and using the item.

local ADDON_NAME = ...

local CHAT_PREFIX = "|cffff9900MisketRings|r: "

local db -- saved settings (MisketRingsDB, see the TOC)

local ITEM_CLASS_CONSUMABLE = 0
local ITEM_SUBCLASS_FOOD = 5
local ITEM_SUBCLASS_FOOD_NAME = "Food & Drink"

local BAG_COUNT = NUM_BAG_SLOTS
    or (Constants and Constants.InventoryConstants and Constants.InventoryConstants.NumBagSlots)
    or 4

-- This client has a reagent bag as an extra carried container at index 5,
-- beyond the classic backpack-plus-four layout that OPie itself assumes.
local REAGENT_BAG = 5

-- API shims: this client mixes old and new APIs.

local GetNumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
local GetSlotItemID = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
local GetSlotItemLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
local GetItemInfoCompat = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstantCompat = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetItemSpellCompat = (C_Item and C_Item.GetItemSpell) or GetItemSpell
local GetSpellDescriptionCompat = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
local GetItemCountCompat = (C_Item and C_Item.GetItemCount) or GetItemCount

-- Camping (the WoW Forever camping system). Campfire kits build the fire;
-- every other entry is a profession camp feature placed next to it. The id
-- values come from the Forever client; name is the fallback match, used when
-- the client ships an item under a different ID. kind "campfire" sorts first
-- in the ring.
local CAMP_ITEMS = {
	-- campfire kits below
	{ id = 279981, name = "Basic Campfire Kit", kind = "campfire" },
	{ id = 279961, name = "Journeyman Campfire Kit", kind = "campfire" },
	{ id = 279974, name = "Expert Campfire Kit", kind = "campfire" },
	-- tier 20 camp features below
	{ id = 279956, name = "Mana Well", kind = "feature" },
	{ id = 279944, name = "Sharpening Wheel", kind = "feature" },
	{ id = 279976, name = "Enchanted Lute", kind = "feature" },
	{ id = 279950, name = "Reagent Bot", kind = "feature" },
	{ id = 279968, name = "First Aid Kit", kind = "feature" },
	{ id = 279967, name = "Fish Bowl", kind = "feature" },
	{ id = 279962, name = "Incense Candle", kind = "feature" },
	{ id = 279978, name = "Camp Tent", kind = "feature" },
	{ id = 279960, name = "Lodestone", kind = "feature" },
	{ id = 279979, name = "Camp Chair", kind = "feature" },
	{ id = 279973, name = "Faction Banner", kind = "feature" },
	-- tier 125/140 camp features below
	{ id = 279970, name = "Fermenter", kind = "feature" },
	{ id = 279988, name = "Anvil", kind = "feature" },
	{ id = 279957, name = "Cookie's Feast", kind = "feature" },
	{ id = 279985, name = "Arcane Salvager", kind = "feature" },
	{ id = 279949, name = "Repair Bot", kind = "feature" },
	{ id = 279940, name = "Toxin Study", kind = "feature" },
	{ id = 279965, name = "Fishing Rack", kind = "feature" },
	{ id = 279964, name = "Greenhouse", kind = "feature" },
	{ id = 279941, name = "Tanning Rack", kind = "feature" },
	{ id = 279948, name = "Rock Garden", kind = "feature" },
	{ id = 279969, name = "Field Guide", kind = "feature" },
	{ id = 279943, name = "Spinning Wheel", kind = "feature" },
	-- tier 300 camp features below
	{ id = 279990, name = "Alchemy Laboratory", kind = "feature" },
	{ id = 279955, name = "Master Forge", kind = "feature" },
	{ id = 279987, name = "Arcane Forge", kind = "feature" },
	{ id = 279989, name = "Anarchist's Workbench", kind = "feature" },
	{ id = 279966, name = "Fishing Hut", kind = "feature" },
	{ id = 279947, name = "Seed Hybridizer", kind = "feature" },
	{ id = 279945, name = "Sewing Machine", kind = "feature" },
	{ id = 279952, name = "Molten Foundry", kind = "feature" },
	{ id = 279938, name = "Trapper's Workbench", kind = "feature" },
	{ id = 279982, name = "Iron Oven", kind = "feature" },
	{ id = 279951, name = "Plague Doctor's Laboratory", kind = "feature" },
	{ id = 279959, name = "Loom", kind = "feature" },
	-- camp extras below
	{ id = 211527, name = "Cozy Sleeping Bag", kind = "feature" },
}

local CAMP_KIND, CAMP_BYNAME = {}, {}
for _, entry in ipairs(CAMP_ITEMS) do
    CAMP_KIND[entry.id] = entry.kind
    CAMP_BYNAME[entry.name] = entry.kind
end

-- Camping items are matched by item ID first, then by exact item name (for
-- client builds where an ID shifted), and finally by spell text: any
-- consumable whose use description mentions a campfire counts as a feature.
local function ClassifyCampItem(itemID)
    local kind = CAMP_KIND[itemID]
    if kind then
        return kind
    end
    local name = GetItemInfoCompat(itemID)
    if name then
        kind = CAMP_BYNAME[name]
        if kind then
            return kind
        end
    end
    local _, _, _, _, _, classID = GetItemInfoInstantCompat(itemID)
    if classID ~= ITEM_CLASS_CONSUMABLE then
        return nil
    end
    local _, spellID = GetItemSpellCompat(itemID)
    if not spellID then
        return nil
    end
    local text = GetSpellDescriptionCompat and GetSpellDescriptionCompat(spellID)
    if text and text:lower():find("campfire", 1, true) then
        return "camp"
    end
    return nil
end

-- A spell that lasts some minutes or hours gives a "Well Fed" style buff.
local function HasDuration(spellID)
    local text = GetSpellDescriptionCompat and GetSpellDescriptionCompat(spellID)
    if not text or text == "" then
        return false
    end
    text = text:lower()
    return text:find("%d+%s*min") ~= nil or text:find("%d+%s*hour") ~= nil
end

-- Returns "buff" for food with a lasting buff, "plain" for food and water
-- without one, or nil.
local function ClassifyItem(itemID)
    -- Camping items are consumables with use spells too; they belong to the
    -- Camping ring, never to the food rings.
    if CAMP_KIND[itemID] or CAMP_BYNAME[GetItemInfoCompat(itemID) or ""] then
        return nil
    end
    local spellName, spellID = GetItemSpellCompat(itemID)
    if not spellID then
        return nil
    end

    -- Food and drink spells are food. No duration means plain food or water
    -- (conjured bread, water, fruit). Any item class counts here: some food
    -- items are not marked consumable in the item data.
    if spellName == "Food" or spellName == "Drink" then
        if HasDuration(spellID) then
            return "buff"
        end
        return "plain"
    end

    -- Other buff food must be a "Food & Drink" type consumable. This keeps
    -- elixirs, flasks, potions, scrolls, and cooking campfires out of the ring.
    local _, _, _, _, _, classID, subClass = GetItemInfoInstantCompat(itemID)
    if classID ~= ITEM_CLASS_CONSUMABLE then
        return nil
    end
    if HasDuration(spellID) then
        local isFoodType = subClass == ITEM_SUBCLASS_FOOD or subClass == ITEM_SUBCLASS_FOOD_NAME
        if isFoodType then
            return "buff"
        end
    end
    return nil
end

-- Container helpers. The client normally reports an item ID per bag slot;
-- some items only come back through the item link, so that is the fallback.
-- pcall guards against container indices the client does not support.
local function BagSlots(bag)
    local ok, num = pcall(GetNumSlots, bag)
    return ok and num or 0
end

local function GetSlotItem(bag, slot)
    local ok, itemID = pcall(GetSlotItemID, bag, slot)
    if ok and itemID then
        return itemID
    end
    local okLink, link = pcall(GetSlotItemLink, bag, slot)
    if okLink and link then
        return tonumber(link:match("item:(%d+)"))
    end
end

-- Bag scan (keyring and reagent bag included). Returns three lists, each
-- one entry per item type: { id, name }. plain and buff are food; camp holds
-- camping items, campfire kits first.
local function ScanBags()
    local seen, plain, buff, camp = {}, {}, {}, {}
    for bag = -2, math.max(BAG_COUNT, REAGENT_BAG) do
        for slot = 1, BagSlots(bag) do
            local itemID = GetSlotItem(bag, slot)
            if itemID and not seen[itemID] then
                seen[itemID] = true
                local kind = ClassifyItem(itemID)
                if kind then
                    local name = GetItemInfoCompat(itemID) or ("Item " .. itemID)
                    local _, _, _, _, _, classID, subClass = GetItemInfoInstantCompat(itemID)
                    local entry = { id = itemID, name = name, kind = kind }
                    if kind == "buff" then
                        buff[#buff + 1] = entry
                    else
                        -- Remember if it is food or drink, for list ordering.
                        local spellName = GetItemSpellCompat(itemID)
                        entry.spell, entry.class, entry.subClass = spellName, classID, subClass
                        plain[#plain + 1] = entry
                    end
                else
                    local campKind = ClassifyCampItem(itemID)
                    if campKind then
                        local name = GetItemInfoCompat(itemID) or ("Item " .. itemID)
                        camp[#camp + 1] = { id = itemID, name = name, kind = campKind, camp = true }
                    end
                end
            end
        end
    end
    -- Bank sweep, Camping ring only: camping items stored in the bank are
    -- listed too (muted color), since they can only be used while at the
    -- bank. The bank is the main storage tab (-1) and bank bag slots; the
    -- reagent bag (5) is carried, so it is not part of this sweep. Carried
    -- copies win: they are scanned first and deduped by ID. The bank is only
    -- known to the client after it has been opened this session; visiting
    -- the bank triggers a bag update and re-syncs.
    if db and db.bankCamping ~= false then
        for _, bag in ipairs({ -1, 6, 7, 8, 9, 10, 11, 12, 13 }) do
            for slot = 1, BagSlots(bag) do
                local itemID = GetSlotItem(bag, slot)
                if itemID and not seen[itemID] then
                    local campKind = ClassifyCampItem(itemID)
                    if campKind then
                        seen[itemID] = true
                        local name = GetItemInfoCompat(itemID) or ("Item " .. itemID)
                        camp[#camp + 1] = { id = itemID, name = name, kind = campKind, camp = true, bank = true }
                    end
                end
            end
        end
    end
    table.sort(plain, function(a, b) return a.name < b.name end)
    table.sort(buff, function(a, b) return a.name < b.name end)
    table.sort(camp, function(a, b)
        local rank = { campfire = 1, feature = 2, camp = 3 }
        local ra, rb = (a.bank and 10 or 0) + rank[a.kind], (b.bank and 10 or 0) + rank[b.kind]
        if ra ~= rb then
            return ra < rb
        end
        return a.name < b.name
    end)
    return plain, buff, camp
end

-- Best plain food and drink: priority lists copied from the AutoPotion addon
-- (Core/Food/Forever.lua and Core/Drink/Forever.lua), highest tier first.
-- buff = true marks stat ("Well Fed") food; those are skipped when picking
-- the best plain food or drink. They come back from the bag scan instead.
local FOOD_PRIORITY = {
	-- plain food below
	{ id = 22895, buff = false }, -- conjuredCinnamonRoll
	{ id = 8076, buff = false }, -- conjuredSweetRoll
	{ id = 8075, buff = false }, -- conjuredSourdough
	{ id = 1487, buff = false }, -- conjuredPumpernickel
	{ id = 1114, buff = false }, -- conjuredRye
	{ id = 1113, buff = false }, -- conjuredBread
	{ id = 5349, buff = false }, -- conjuredMuffin
	{ id = 282018, buff = false }, -- restorativeBread
	-- buff food below
	{ id = 238638, buff = true }, -- filetOFlank
	{ id = 250066, buff = true }, -- soaringPamplona
	{ id = 250067, buff = true }, -- batHachee
	{ id = 250068, buff = true }, -- savoryTurtleStew
	{ id = 250069, buff = true }, -- flankAuPoivre
	{ id = 250070, buff = true }, -- bearBruscitti
	{ id = 250071, buff = true }, -- steamingStagSteak
	{ id = 250072, buff = true }, -- swiftstrikeSteak
	{ id = 250075, buff = true }, -- prehistoricPulledRaptor
	{ id = 267341, buff = true }, -- sweetpawJam
	{ id = 13935, buff = true }, -- bakedSalmonForever
	{ id = 13933, buff = true }, -- lobsterStewForever
	{ id = 13932, buff = true }, -- poachedSunscaleSalmonForever
	{ id = 250065, buff = true }, -- savoryStagSliders
	{ id = 250076, buff = true }, -- raptorRouladen
	{ id = 286152, buff = true }, -- platedArmorfish
	{ id = 8957, buff = true }, -- spinefinHalibutForever
	{ id = 13930, buff = true }, -- filetOfRedgillForever
	{ id = 6887, buff = true }, -- spottedYellowtailForever
	{ id = 250073, buff = true }, -- ragingRaptorRibs
	{ id = 250074, buff = true }, -- bearBrisket
	{ id = 250078, buff = true }, -- giantScrambledEggs
	{ id = 274971, buff = true }, -- brinySeafoodStew
	{ id = 274976, buff = true }, -- plainOlPaletusk
	{ id = 8364, buff = true }, -- mithrilHeadTroutForever
	{ id = 4594, buff = true }, -- rockscaleCodForever
	{ id = 4593, buff = true }, -- bristleWhiskerCatfishForever
	{ id = 2685, buff = true }, -- succulentPorkRibsForever
	{ id = 4592, buff = true }, -- longjawMudSnapperForever
	{ id = 268912, buff = true }, -- expiringCrabCake
	{ id = 268913, buff = true }, -- expiringCrocoliskSteak
	{ id = 250077, buff = true }, -- twiceSpicedRaptorSlice
	{ id = 250080, buff = true }, -- breakfastOmelette
	{ id = 733, buff = true }, -- westfallStewForever
	{ id = 787, buff = true }, -- slitherskinMackerelForever
	{ id = 250079, buff = true }, -- tastyRaptorBites
	{ id = 263509, buff = true }, -- skywallSouffle
	{ id = 263512, buff = true }, -- pincerBites
	{ id = 2682, buff = true }, -- cookedCrabClawForever
	{ id = 6316, buff = true }, -- lochFrenzyDelightForever
	{ id = 5095, buff = true }, -- rainbowFinAlbacoreForever
	{ id = 6890, buff = true }, -- smokedBearMeatForever
	{ id = 6290, buff = true }, -- brilliantSmallfishForever
	{ id = 2681, buff = true }, -- roastedBoarMeatForever
	{ id = 21023, buff = true }, -- dirgesKickinChimaerokChops
	{ id = 20452, buff = true }, -- smokedDesertDumplings
	{ id = 18254, buff = true }, -- runnTumTuberSurprise
	{ id = 13810, buff = true }, -- blessedSunfruit
	{ id = 13934, buff = true }, -- mightfishSteak
	{ id = 18045, buff = true }, -- tenderWolfSteak
	{ id = 287973, buff = true }, -- tenderWolfSteakForever
	{ id = 12216, buff = true }, -- spicedChiliCrab
	{ id = 12218, buff = true }, -- monsterOmelet
	{ id = 16971, buff = true }, -- clamletteSurprise
	{ id = 13928, buff = true }, -- grilledSquid
	{ id = 287974, buff = true }, -- grilledSquidForever
	{ id = 13931, buff = true }, -- nightfinSoup
	{ id = 12215, buff = true }, -- heavyKodoStew
	{ id = 17222, buff = true }, -- spiderSausage
	{ id = 13929, buff = true }, -- hotSmokedBass
	{ id = 13927, buff = true }, -- cookedGlossyMightfish
	{ id = 21217, buff = true }, -- sagefishDelight
	{ id = 12213, buff = true }, -- carrionSurprise
	{ id = 6038, buff = true }, -- giantClamScorcho
	{ id = 13851, buff = true }, -- hotWolfRibs
	{ id = 12212, buff = true }, -- jungleStew
	{ id = 12214, buff = true }, -- mysteryStew
	{ id = 12210, buff = true }, -- roastRaptor
	{ id = 3729, buff = true }, -- soothingTurtleBisque
	{ id = 12211, buff = true }, -- spicedWolfRibs
	{ id = 4457, buff = true }, -- barbecuedBuzzardWing
	{ id = 20074, buff = true }, -- heavyCrocoliskStew
	{ id = 3728, buff = true }, -- tastyLionSteak
	{ id = 3726, buff = true }, -- bigBearSteak
	{ id = 3664, buff = true }, -- crocoliskGumbo
	{ id = 3665, buff = true }, -- curiouslyTastyOmelet
	{ id = 3666, buff = true }, -- gooeySpiderCake
	{ id = 5527, buff = true }, -- goblinDeviledClams
	{ id = 3727, buff = true }, -- hotLionChops
	{ id = 5480, buff = true }, -- leanVenison
	{ id = 12209, buff = true }, -- leanWolfSteak
	{ id = 3663, buff = true }, -- murlocFinSoup
	{ id = 1017, buff = true }, -- seasonedWolfKabob
	{ id = 5479, buff = true }, -- crispyLizardTail
	{ id = 21072, buff = true }, -- smokedSagefish
	{ id = 1082, buff = true }, -- redridgeGoulash
	{ id = 2684, buff = true }, -- coyoteSteak
	{ id = 2683, buff = true }, -- crabCake
	{ id = 2687, buff = true }, -- dryPorkRibs
	{ id = 3220, buff = true }, -- bloodSausage
	{ id = 3662, buff = true }, -- crocoliskSteak
	{ id = 5476, buff = true }, -- filletOfFrenzy
	{ id = 724, buff = true }, -- goretuskLiverPie
	{ id = 5477, buff = true }, -- striderStew
	{ id = 2888, buff = true }, -- beerBastedBoarRibs
	{ id = 12224, buff = true }, -- crispyBatWing
	{ id = 6888, buff = true }, -- herbBakedEgg
	{ id = 5472, buff = true }, -- kaldoreiSpiderKabob
	{ id = 5474, buff = true }, -- roastedKodoMeat
	{ id = 2680, buff = true }, -- spicedWolfMeat
	{ id = 17199, buff = true }, -- badEggNog
	{ id = 17198, buff = true }, -- eggNog
	{ id = 17197, buff = true }, -- gingerbreadCookie
	{ id = 7807, buff = true }, -- candyBar
	{ id = 7808, buff = true }, -- chocolateSquare
	{ id = 7806, buff = true }, -- lollipop
	{ id = 21254, buff = true }, -- winterVeilCookie
	{ id = 11584, buff = true }, -- cactusAppleSurprise
	-- plain food below
	{ id = 19301, buff = false }, -- alteracMannaBiscuit
	{ id = 262433, buff = false }, -- ketharasHyjalStew
	{ id = 20031, buff = false }, -- essenceMango
	{ id = 13724, buff = false }, -- enrichedMannaBiscuit
	{ id = 21215, buff = false }, -- graccusMinceMeatFruitcake
	{ id = 23172, buff = false }, -- refreshingRedApple
	{ id = 20516, buff = false }, -- bobbingApple
	{ id = 3448, buff = false }, -- sengginRoot
	{ id = 1401, buff = false }, -- greenTeaLeaf
	{ id = 8952, buff = false }, -- roastedQuail
	{ id = 287963, buff = false }, -- roastedQuailForever
	{ id = 8932, buff = false }, -- alteracSwiss
	{ id = 21031, buff = false }, -- cabbageKimchi
	{ id = 19225, buff = false }, -- deepFriedCandybar
	{ id = 8953, buff = false }, -- deepFriedPlantains
	{ id = 8948, buff = false }, -- driedKingBolete
	{ id = 23160, buff = false }, -- friendshipBread
	{ id = 11444, buff = false }, -- grimGuzzlerBoar
	{ id = 8950, buff = false }, -- homemadeCherryPie
	{ id = 11415, buff = false }, -- mixedBerries
	{ id = 21033, buff = false }, -- radishKimchi
	{ id = 16171, buff = false }, -- shinsollo
	{ id = 12763, buff = false }, -- ungoroEtherfruit
	{ id = 22324, buff = false }, -- winterKimchi
	{ id = 250081, buff = false }, -- clamLinguine
	{ id = 260627, buff = false }, -- savoryShendralarSteak
	{ id = 260628, buff = false }, -- stuffedPumpkin
	{ id = 278122, buff = false }, -- carrotSalad
	{ id = 13893, buff = false }, -- largeRawMightfish
	{ id = 18255, buff = false }, -- runnTumTuber
	{ id = 4599, buff = false }, -- curedHamSteak
	{ id = 18635, buff = false }, -- bellarasNutterbar
	{ id = 19306, buff = false }, -- crunchyFrog
	{ id = 21030, buff = false }, -- darnassusKimchiPie
	{ id = 3927, buff = false }, -- fineAgedCheddar
	{ id = 9681, buff = false }, -- grilledKingCrawlerLegs
	{ id = 16168, buff = false }, -- heavenPeach
	{ id = 4602, buff = false }, -- moonHarvestPumpkin
	{ id = 4608, buff = false }, -- rawBlackTruffle
	{ id = 4601, buff = false }, -- softBananaBread
	{ id = 17408, buff = false }, -- spicyBeefstick
	{ id = 21552, buff = false }, -- stripedYellowtail
	{ id = 16766, buff = false }, -- undermineClamChowder
	{ id = 13546, buff = false }, -- bloodbellyFish
	{ id = 249796, buff = false }, -- hyjalBerries
	{ id = 260624, buff = false }, -- pristinePeach
	{ id = 260625, buff = false }, -- garnishedRiceCake
	{ id = 13755, buff = false }, -- winterSquid
	{ id = 3771, buff = false }, -- wildHogShank
	{ id = 4607, buff = false }, -- deliciousCaveMold
	{ id = 4539, buff = false }, -- goldenbarkApple
	{ id = 17407, buff = false }, -- graccusHomemadeMeatPie
	{ id = 18632, buff = false }, -- moonbrookRiotTaffy
	{ id = 4544, buff = false }, -- mulgoreSpiceBread
	{ id = 19224, buff = false }, -- redHotWings
	{ id = 1707, buff = false }, -- stormwindBrie
	{ id = 16169, buff = false }, -- wildRicecake
	{ id = 6807, buff = false }, -- frogLegStew
	{ id = 260623, buff = false }, -- candiedFruitSampler
	{ id = 278118, buff = false }, -- richBroth
	{ id = 278120, buff = false }, -- fruitPlatter
	{ id = 11951, buff = false }, -- whipperRootTuber
	{ id = 3770, buff = false }, -- muttonChop
	{ id = 422, buff = false }, -- dwarvenMild
	{ id = 4542, buff = false }, -- moistCornbread
	{ id = 19305, buff = false }, -- pickledKodoFoot
	{ id = 4538, buff = false }, -- snapvineWatermelon
	{ id = 4606, buff = false }, -- spongyMorel
	{ id = 16170, buff = false }, -- steamedMandu
	{ id = 7228, buff = false }, -- tigulesStrawberryIceCream
	{ id = 5478, buff = false }, -- digRatStew
	{ id = 248613, buff = false }, -- lightningInABottle
	{ id = 278121, buff = false }, -- smokedSausage
	{ id = 5473, buff = false }, -- scorpidSurprise
	{ id = 5526, buff = false }, -- clamChowder
	{ id = 2287, buff = false }, -- haunchOfMeat
	{ id = 414, buff = false }, -- dalaranSharp
	{ id = 12238, buff = false }, -- darkshoreGrouper
	{ id = 17119, buff = false }, -- deeprunRatKabob
	{ id = 5066, buff = false }, -- fissurePlant
	{ id = 4541, buff = false }, -- freshlyBakedBread
	{ id = 17406, buff = false }, -- holidayCheesewheel
	{ id = 4605, buff = false }, -- redSpeckledMushroom
	{ id = 19304, buff = false }, -- spicedBeefJerky
	{ id = 18633, buff = false }, -- styleensSourSuckerpop
	{ id = 4537, buff = false }, -- telabimBanana
	{ id = 16167, buff = false }, -- versicolorTreat
	{ id = 1326, buff = false }, -- sauteedSunfish
	{ id = 252026, buff = false }, -- gustberryPie
	{ id = 252029, buff = false }, -- hippogryphFlank
	{ id = 252030, buff = false }, -- pungentSkycheddar
	{ id = 252032, buff = false }, -- redDeliciousStormapple
	{ id = 278117, buff = false }, -- hardBoiledEggs
	{ id = 117, buff = false }, -- toughJerky
	{ id = 5525, buff = false }, -- boiledClamsForever
	{ id = 16166, buff = false }, -- beanSoup
	{ id = 17344, buff = false }, -- candyCane
	{ id = 2679, buff = false }, -- charredWolfMeat
	{ id = 19223, buff = false }, -- darkmoonDog
	{ id = 2070, buff = false }, -- darnassianBleu
	{ id = 4604, buff = false }, -- forestMushroomCap
	{ id = 7097, buff = false }, -- legMeat
	{ id = 5057, buff = false }, -- ripeWatermelon
	{ id = 4536, buff = false }, -- shinyRedApple
	{ id = 4656, buff = false }, -- smallPumpkin
	{ id = 4540, buff = false }, -- toughHunkOfBread
	{ id = 961, buff = false }, -- healingHerb
	{ id = 19995, buff = false }, -- harvestBoar
	{ id = 19696, buff = false }, -- harvestBread
	{ id = 19996, buff = false }, -- harvestFish
	{ id = 19994, buff = false }, -- harvestFruit
	{ id = 252022, buff = false }, -- galestriderJerky
	{ id = 252023, buff = false }, -- zaalanarrSharp
	{ id = 252028, buff = false }, -- freshGustberryBread
	{ id = 267474, buff = false }, -- galesweptForestshroom
	{ id = 278119, buff = false }, -- breadWithButter
	{ id = 278569, buff = false }, -- yesterdaysLeftovers
	{ id = 6299, buff = false }, -- sicklyLookingFish
	{ id = 11109, buff = false }, -- specialChickenFeed
	{ id = 278265, buff = false }, -- nutritiousSlimeSludge
	{ id = 21235, buff = false }, -- winterVeilRoast
}

local DRINK_PRIORITY = {
	-- plain food below
	{ id = 8079, buff = false }, -- conjuredCrystalWater
	{ id = 8078, buff = false }, -- conjuredSparklingWater
	{ id = 8077, buff = false }, -- conjuredMineralWater
	{ id = 3772, buff = false }, -- conjuredSpringWater
	{ id = 2136, buff = false }, -- conjuredPurifiedWater
	{ id = 2288, buff = false }, -- conjuredFreshWater
	{ id = 5350, buff = false }, -- conjuredWater
	{ id = 282018, buff = false }, -- restorativeBread
	-- buff food below
	{ id = 249870, buff = true }, -- sagesTea
	{ id = 249876, buff = true }, -- wickedSmoothie
	{ id = 249869, buff = true }, -- sunnyTea
	{ id = 249875, buff = true }, -- spicySmoothie
	{ id = 249868, buff = true }, -- triageTea
	{ id = 249874, buff = true }, -- calcifiedSmoothie
	{ id = 10841, buff = true }, -- goldthornTeaForever
	{ id = 249867, buff = true }, -- rootTea
	{ id = 249873, buff = true }, -- mrrgglSmrrthle
	{ id = 249866, buff = true }, -- royalTea
	{ id = 249872, buff = true }, -- slimySmoothie
	{ id = 249865, buff = true }, -- peaceTea
	{ id = 249871, buff = true }, -- venomousSmoothie
	-- plain food below
	{ id = 20031, buff = false }, -- essenceMango
	{ id = 13724, buff = false }, -- enrichedMannaBiscuit
	{ id = 19301, buff = false }, -- alteracMannaBiscuit
	{ id = 21215, buff = false }, -- graccusMinceMeatFruitcake
	{ id = 23172, buff = false }, -- refreshingRedApple
	{ id = 262433, buff = false }, -- ketharasHyjalStew
	{ id = 3448, buff = false }, -- sengginRoot
	{ id = 1401, buff = false }, -- greenTeaLeaf
	{ id = 231778, buff = false }, -- mountainSpringWater
	{ id = 18300, buff = false }, -- hyjalNectar
	{ id = 8766, buff = false }, -- morningGloryDew
	{ id = 287964, buff = false }, -- morningGloryDewForever
	{ id = 1645, buff = false }, -- moonberryJuice
	{ id = 19300, buff = false }, -- bottledWinterspringWater
	{ id = 1708, buff = false }, -- sweetNectar
	{ id = 4791, buff = false }, -- enchantedWater
	{ id = 1205, buff = false }, -- melonJuice
	{ id = 9451, buff = false }, -- bubblingWater
	{ id = 19299, buff = false }, -- fizzyFaireDrink
	{ id = 1179, buff = false }, -- iceColdMilk
	{ id = 17404, buff = false }, -- blendedBeanBrew
	{ id = 252027, buff = false }, -- gustberryJuice
	{ id = 159, buff = false }, -- refreshingSpringWater
	{ id = 252031, buff = false }, -- crispSpringWater
}

-- Forever restore values for plain food and drink, keyed by item ID. Items
-- with the same key are equally valued consumables; BestFromList uses this
-- to finish the smallest stack first among equal picks. Values come from the
-- same AutoPotion Forever item tables as the priority lists above.
local ITEM_RESTORE = {
	[117] = "hp=75.6", -- Tough Jerky
	[159] = "mp=190.8", -- Refreshing Spring Water
	[414] = "hp=306.6", -- Dalaran Sharp
	[422] = "hp=691.2", -- Dwarven Mild
	[961] = "hp=75.6", -- Healing Herb
	[1113] = "hp=306.6", -- Conjured Bread
	[1114] = "hp=691.2", -- Conjured Rye
	[1179] = "mp=546", -- Ice Cold Milk
	[1205] = "mp=1046.4", -- Melon Juice
	[1326] = "hp=306.6", -- Sauteed Sunfish
	[1401] = "hp=30,mp=60", -- Green Tea Leaf
	[1487] = "hp=1096.2", -- Conjured Pumpernickel
	[1645] = "mp=2490", -- Moonberry Juice
	[1707] = "hp=1096.2", -- Stormwind Brie
	[1708] = "mp=1679.4", -- Sweet Nectar
	[2070] = "hp=75.6", -- Darnassian Bleu
	[2136] = "mp=1046.4", -- Conjured Purified Water
	[2287] = "hp=306.6", -- Haunch of Meat
	[2288] = "mp=546", -- Conjured Fresh Water
	[2679] = "hp=75.6", -- Charred Wolf Meat
	[3448] = "hp=294,mp=294", -- Senggin Root
	[3770] = "hp=691.2", -- Mutton Chop
	[3771] = "hp=1096.2", -- Wild Hog Shank
	[3772] = "mp=1679.4", -- Conjured Spring Water
	[3927] = "hp=1740", -- Fine Aged Cheddar
	[4536] = "hp=75.6", -- Shiny Red Apple
	[4537] = "hp=306.6", -- Tel'Abim Banana
	[4538] = "hp=691.2", -- Snapvine Watermelon
	[4539] = "hp=1096.2", -- Goldenbark Apple
	[4540] = "hp=75.6", -- Tough Hunk of Bread
	[4541] = "hp=306.6", -- Freshly Baked Bread
	[4542] = "hp=691.2", -- Moist Cornbread
	[4544] = "hp=1096.2", -- Mulgore Spice Bread
	[4599] = "hp=1740", -- Cured Ham Steak
	[4601] = "hp=1740", -- Soft Banana Bread
	[4602] = "hp=1740", -- Moon Harvest Pumpkin
	[4604] = "hp=75.6", -- Forest Mushroom Cap
	[4605] = "hp=306.6", -- Red-speckled Mushroom
	[4606] = "hp=691.2", -- Spongy Morel
	[4607] = "hp=1096.2", -- Delicious Cave Mold
	[4608] = "hp=1740", -- Raw Black Truffle
	[4656] = "hp=75.6", -- Small Pumpkin
	[4791] = "mp=1679.4", -- Enchanted Water
	[5057] = "hp=75.6", -- Ripe Watermelon
	[5066] = "hp=306.6", -- Fissure Plant
	[5349] = "hp=75.6", -- Conjured Muffin
	[5350] = "mp=190.8", -- Conjured Water
	[5473] = "hp=294", -- Scorpid Surprise
	[5478] = "hp=691.2", -- Dig Rat Stew
	[5525] = "hp=75.6", -- Boiled Clams
	[5526] = "hp=306.6", -- Clam Chowder
	[6299] = "hp=39", -- Sickly Looking Fish
	[6807] = "hp=1096.2", -- Frog Leg Stew
	[7097] = "hp=75.6", -- Leg Meat
	[7228] = "hp=691.2", -- Tigule's Strawberry Ice Cream
	[8075] = "hp=1740", -- Conjured Sourdough
	[8076] = "hp=2688", -- Conjured Sweet Roll
	[8077] = "mp=2490", -- Conjured Mineral Water
	[8078] = "mp=3666", -- Conjured Sparkling Water
	[8079] = "mp=5250", -- Conjured Crystal Water
	[8766] = "mp=3666", -- Morning Glory Dew
	[8932] = "hp=2688", -- Alterac Swiss
	[8948] = "hp=2688", -- Dried King Bolete
	[8950] = "hp=2688", -- Homemade Cherry Pie
	[8952] = "hp=2688", -- Roasted Quail
	[8953] = "hp=2688", -- Deep Fried Plantains
	[9451] = "mp=1046.4", -- Bubbling Water
	[9681] = "hp=1740", -- Grilled King Crawler Legs
	[11109] = "hp=39", -- Special Chicken Feed
	[11415] = "hp=2688", -- Mixed Berries
	[11444] = "hp=2688", -- Grim Guzzler Boar
	[11951] = "hp=1000", -- Whipper Root Tuber
	[12238] = "hp=306.6", -- Darkshore Grouper
	[12763] = "hp=2688", -- Un'Goro Etherfruit
	[13546] = "hp=1740", -- Bloodbelly Fish
	[13724] = "hp=2688,mp=4410", -- Enriched Manna Biscuit
	[13755] = "hp=1096.2", -- Winter Squid
	[13893] = "hp=1740", -- Large Raw Mightfish
	[16166] = "hp=75.6", -- Bean Soup
	[16167] = "hp=306.6", -- Versicolor Treat
	[16168] = "hp=1740", -- Heaven Peach
	[16169] = "hp=1096.2", -- Wild Ricecake
	[16170] = "hp=691.2", -- Steamed Mandu
	[16171] = "hp=2688", -- Shinsollo
	[16766] = "hp=1740", -- Undermine Clam Chowder
	[17119] = "hp=306.6", -- Deeprun Rat Kabob
	[17344] = "hp=75.6", -- Candy Cane
	[17404] = "mp=546", -- Blended Bean Brew
	[17406] = "hp=306.6", -- Holiday Cheesewheel
	[17407] = "hp=1096.2", -- Graccu's Homemade Meat Pie
	[17408] = "hp=1740", -- Spicy Beefstick
	[18255] = "hp=1740", -- Runn Tum Tuber
	[18300] = "mp=5250", -- Hyjal Nectar
	[18632] = "hp=1096.2", -- Moonbrook Riot Taffy
	[18633] = "hp=306.6", -- Styleen's Sour Suckerpop
	[18635] = "hp=1740", -- Bellara's Nutterbar
	[19223] = "hp=75.6", -- Darkmoon Dog
	[19224] = "hp=1096.2", -- Red Hot Wings
	[19225] = "hp=2688", -- Deep Fried Candybar
	[19299] = "mp=1046.4", -- Fizzy Faire Drink
	[19300] = "mp=2490", -- Bottled Winterspring Water
	[19301] = "hp=5514,mp=4410", -- Alterac Manna Biscuit
	[19304] = "hp=306.6", -- Spiced Beef Jerky
	[19305] = "hp=691.2", -- Pickled Kodo Foot
	[19306] = "hp=1740", -- Crunchy Frog
	[19696] = "hpPct=50", -- Harvest Bread
	[19994] = "hpPct=50", -- Harvest Fruit
	[19995] = "hpPct=50", -- Harvest Boar
	[19996] = "hpPct=50", -- Harvest Fish
	[20031] = "hp=3186,mp=4410", -- Essence Mango
	[20516] = "hpPct=48", -- Bobbing Apple
	[21030] = "hp=1740", -- Darnassus Kimchi Pie
	[21031] = "hp=2688", -- Cabbage Kimchi
	[21033] = "hp=2688", -- Radish Kimchi
	[21215] = "hpPct=100", -- Graccu's Mince Meat Fruitcake
	[21235] = "hpPct=50", -- Winter Veil Roast
	[21552] = "hp=1740", -- Striped Yellowtail
	[22324] = "hp=2688", -- Winter Kimchi
	[22895] = "hp=3978", -- Conjured Cinnamon Roll
	[23160] = "hp=2688", -- Friendship Bread
	[23172] = "hpPct=100", -- Refreshing Red Apple
	[231778] = "mp=6378", -- Mountain Spring Water
	[248613] = "hp=691.2", -- Lightning in a Bottle
	[249796] = "hp=1740", -- Hyjal Berries
	[250081] = "hp=2688", -- Clam Linguine
	[252022] = "hp=75.6", -- Galestrider Jerky
	[252023] = "hp=75.6", -- Zaalanarr Sharp
	[252026] = "hp=306.6", -- Gustberry Pie
	[252027] = "mp=546", -- Gustberry Juice
	[252028] = "hp=75.6", -- Fresh Gustberry Bread
	[252029] = "hp=306.6", -- Hippogryph Flank
	[252030] = "hp=306.6", -- Pungent Skycheddar
	[252031] = "mp=190.8", -- Crisp Spring Water
	[252032] = "hp=306.6", -- Red Delicious Stormapple
	[260623] = "hp=1096.2", -- Candied Fruit Sampler
	[260624] = "hp=1740", -- Pristine Peach
	[260625] = "hp=1740", -- Garnished Rice Cake
	[260627] = "hp=2688", -- Savory Shen'dralar Steak
	[260628] = "hp=2688", -- Stuffed Pumpkin
	[262433] = "hp=5514,mp=5514", -- Ketharas' Hyjal Stew
	[267474] = "hp=75.6", -- Galeswept Forestshroom
	[278117] = "hp=306.6", -- Hard Boiled Eggs
	[278118] = "hp=1096.2", -- Rich Broth
	[278119] = "hp=75.6", -- Bread with Butter
	[278120] = "hp=1096.2", -- Fruit Platter
	[278121] = "hp=691.2", -- Smoked Sausage
	[278122] = "hp=2688", -- Carrot Salad
	[278265] = "hp=39", -- Nutritious Slime Sludge
	[278569] = "hp=75.6", -- Yesterday's Leftovers
	[282018] = "hpPct=100,mpPct=100", -- Restorative Bread
	[287963] = "hp=2688", -- Roasted Quail
	[287964] = "mp=2934", -- Morning Glory Dew
}

-- Slice colors by item name keyword. Applied with OPie.UI:SetDisplayOptions.
local COLOR_PATTERNS = {
    {"water", .35,.55,.95}, {"juice", .45,.72,.95}, {"milk", .92,.90,.85},
    {"dew", .40,.65,.95}, {"tea", .48,.66,.40}, {"coffee", .42,.30,.20}, {"brew", .62,.45,.22},
    {"bread", .82,.66,.42}, {"muffin", .82,.66,.42}, {"biscuit", .80,.65,.40}, {"cracker", .85,.72,.45},
    {"toast", .80,.62,.38}, {"dough", .85,.75,.55}, {"sandwich", .80,.68,.45},
    {"cheese", .92,.80,.30},
    {"fish", .25,.68,.62}, {"salmon", .85,.55,.50}, {"trout", .25,.68,.62}, {"tuna", .30,.60,.65},
    {"clam", .75,.70,.60}, {"crab", .90,.50,.40}, {"lobster", .90,.45,.35}, {"shrimp", .95,.72,.60},
    {"snapper", .25,.68,.62}, {"mackerel", .30,.62,.65}, {"bass", .30,.62,.65}, {"eel", .35,.55,.55},
    {"squid", .70,.60,.70}, {"soup", .85,.50,.22}, {"stew", .82,.48,.22}, {"chowder", .88,.62,.35},
    {"broth", .85,.58,.30}, {"gumbo", .80,.45,.25}, {"chili", .85,.35,.25},
    {"egg", .93,.86,.62}, {"omelet", .90,.78,.50},
    {"mushroom", .72,.60,.45}, {"glowcap", .40,.80,.70}, {"cactus", .45,.70,.40},
    {"apple", .80,.30,.30}, {"orange", .90,.55,.20}, {"lemon", .92,.88,.30}, {"lime", .55,.85,.35},
    {"melon", .55,.80,.35}, {"berry", .60,.35,.65}, {"berries", .60,.35,.65}, {"grape", .60,.40,.75},
    {"banana", .92,.85,.35}, {"peach", .95,.65,.50}, {"pear", .70,.82,.40}, {"plum", .65,.40,.70},
    {"cherry", .90,.30,.40}, {"mango", .92,.62,.25}, {"papaya", .92,.60,.35}, {"fig", .60,.40,.55},
    {"cake", .95,.60,.70}, {"cookie", .85,.65,.40}, {"candy", .95,.55,.75}, {"sweet", .95,.60,.75},
    {"honey", .95,.75,.25}, {"sugar", .95,.92,.90}, {"cocoa", .45,.30,.20}, {"chocolate", .45,.30,.20},
    {"corn", .90,.80,.30}, {"rice", .92,.90,.82}, {"noodle", .90,.75,.45}, {"pasta", .90,.75,.45},
    {"spaghetti", .90,.75,.45}, {"ramen", .90,.75,.45}, {"pie", .90,.60,.35},
    {"spicy", .90,.35,.25}, {"hot", .88,.38,.25},
    {"meat", .58,.40,.28}, {"steak", .58,.40,.28}, {"ribs", .58,.40,.28}, {"roast", .58,.40,.28},
    {"ham", .75,.50,.45}, {"bacon", .80,.50,.35}, {"sausage", .70,.45,.30},
    {"venison", .58,.40,.28}, {"bear", .58,.40,.28}, {"wolf", .55,.42,.30}, {"lion", .62,.45,.30},
    {"boar", .58,.40,.28}, {"raptor", .55,.45,.28}, {"lizard", .55,.48,.30}, {"crocolisk", .55,.48,.30},
    {"spider", .55,.45,.40}, {"vulture", .60,.48,.35}, {"wroat", .58,.40,.28}, {"worm", .60,.50,.35},
    {"mutton", .65,.45,.30}, {"pork", .68,.45,.35}, {"chicken", .82,.68,.50}, {"turkey", .80,.62,.42},
    {"duck", .70,.55,.40}, {"quail", .78,.62,.42}, {"poultry", .82,.68,.50}, {"kabob", .70,.48,.30},
    {"kebab", .70,.48,.30},
}

local function SliceColor(entry)
    local name = (entry.name or ""):lower()
    for _, row in ipairs(COLOR_PATTERNS) do
        if name:find(row[1], 1, true) then
            return row[2], row[3], row[4]
        end
    end
    if entry.kind == "buff" then
        return 0.88, 0.66, 0.28
    end
    return 0.45, 0.52, 0.60
end

-- Camping slice colors: ember orange for campfires, green for camp
-- features, and a muted gray-green for items still sitting in the bank.
local function CampColor(entry)
    if entry.bank then
        return 0.42, 0.52, 0.42
    end
    if entry.kind == "campfire" then
        return 0.95, 0.48, 0.15
    end
    return 0.42, 0.72, 0.45
end

-- OPie wiring.

local OPieUI = OPie.UI
local AB = OPie.ActionBook and OPie.ActionBook:compatible(2, 14)

if not AB then
    return
end

-- Three rings. The root food ring holds the best picks plus one nested slice
-- that opens the buff food ring; the camping ring is standalone. The user
-- sees props.name in the OPie settings and binds a key to each ring there.
-- tokenPrefix keeps slice tokens distinct per ring: OPie requires entry
-- tokens to be unique across all rings.
local rootRing = { id = "food", key = "MisketRingsFoodDrink", title = "MisketRing: Food & Drink", colID = nil, data = {}, lastSig = "", tokenPrefix = "MRF" }
local buffRing = { id = "buff", key = "MisketRingsBuffFood", title = "MisketRing: Buff Food", colID = nil, data = {}, lastSig = "", nestedID = nil, tokenPrefix = "MRB" }
local campRing = { id = "camp", key = "MisketRingsCamping", title = "MisketRing: Camping", colID = nil, data = {}, lastSig = "", tokenPrefix = "MRC" }
local ALL_RINGS = { rootRing, buffRing, campRing }
local RING_ALIASES = {
    food = rootRing, fooddrink = rootRing, root = rootRing,
    buff = buffRing, bufffood = buffRing,
    camp = campRing, camping = campRing,
}

-- Player customizations live in MisketRingsDB.custom[ring.id]:
--   added  = ordered list of item IDs pinned into the ring
--   hidden = item ID -> true for auto-detected items removed from the ring
local function RingCustom(ring)
    if not db then
        return {}, {}
    end
    db.custom = type(db.custom) == "table" and db.custom or {}
    local custom = db.custom[ring.id]
    if type(custom) ~= "table" then
        custom = {}
        db.custom[ring.id] = custom
    end
    if type(custom.added) ~= "table" then custom.added = {} end
    if type(custom.hidden) ~= "table" then custom.hidden = {} end
    return custom.added, custom.hidden
end

local function NormalizeCustomData()
    db.custom = type(db.custom) == "table" and db.custom or {}
    for _, ring in ipairs(ALL_RINGS) do
        local custom = db.custom[ring.id]
        if type(custom) ~= "table" then
            custom = {}
            db.custom[ring.id] = custom
        end
        local added, seen = {}, {}
        if type(custom.added) == "table" then
            for _, id in ipairs(custom.added) do
                id = tonumber(id)
                if id and not seen[id] then
                    seen[id] = true
                    added[#added + 1] = id
                end
            end
        end
        custom.added = added
        local hidden = {}
        if type(custom.hidden) == "table" then
            for k, v in pairs(custom.hidden) do
                local id = tonumber(k)
                if id and v then
                    hidden[id] = true
                end
            end
        end
        custom.hidden = hidden
        for _, id in ipairs(added) do
            hidden[id] = nil
        end
    end
end

-- Resolves a ring argument for the slash commands (case/spacing insensitive).
local function ResolveRing(arg)
    if not arg then
        return nil
    end
    local key = arg:lower():gsub("[^%w]", "")
    return RING_ALIASES[key]
end

-- Builds the slice entry for an item the player pinned into a ring.
local function MakeCustomEntry(ring, itemID)
    local name = GetItemInfoCompat(itemID) or ("Item " .. itemID)
    if ring == campRing then
        return { id = itemID, name = name, kind = ClassifyCampItem(itemID) or "feature", camp = true }
    end
    local kind = ClassifyItem(itemID)
    if ring == buffRing then
        return { id = itemID, name = name, kind = kind or "buff" }
    end
    return { id = itemID, name = name, kind = kind or "plain" }
end

-- The first item of a priority list that is in the bags. Buff food entries
-- are skipped; they are listed separately from the bag scan. notID leaves
-- out one item, so the best drink is never the same item as the best food.
-- hidden skips items the player removed from the ring. Among owned items
-- with the same restore value as the first pick, the smallest count wins so
-- that stack is finished first.
local function BestFromList(list, notID, hidden)
    local bestID, bestCount, bestValue
    for _, e in ipairs(list) do
        if not e.buff and e.id ~= notID and not (hidden and hidden[e.id]) then
            local count = GetItemCountCompat(e.id) or 0
            if count > 0 then
                local value = ITEM_RESTORE[e.id]
                if not bestID then
                    if not value then
                        return e.id
                    end
                    bestID, bestCount, bestValue = e.id, count, value
                elseif value == bestValue and count < bestCount then
                    bestID, bestCount = e.id, count
                end
            end
        end
    end
    return bestID
end

-- Current contents of all rings after applying bag scans and player
-- customizations. Root items do not include the nested buff ring slice yet;
-- Refresh appends that once the buff ring's action slot exists.
local function BuildRingLists()
    local _, rootHidden = RingCustom(rootRing)
    local _, buffHidden = RingCustom(buffRing)
    local _, campHidden = RingCustom(campRing)

    local bestFood = BestFromList(FOOD_PRIORITY, nil, rootHidden)
    local bestDrink = BestFromList(DRINK_PRIORITY, bestFood, rootHidden)
    local _, buff, camp = ScanBags()

    local buffList, buffSeen = {}, {}
    for _, entry in ipairs(buff) do
        if not buffHidden[entry.id] and entry.id ~= bestFood and entry.id ~= bestDrink
            and not buffSeen[entry.id] then
            buffSeen[entry.id] = true
            buffList[#buffList + 1] = entry
        end
    end
    local buffAdded = RingCustom(buffRing)
    for _, itemID in ipairs(buffAdded) do
        if not buffHidden[itemID] and not buffSeen[itemID] then
            buffSeen[itemID] = true
            buffList[#buffList + 1] = MakeCustomEntry(buffRing, itemID)
        end
    end

    local campList, campSeen = {}, {}
    for _, entry in ipairs(camp) do
        if not campHidden[entry.id] and not campSeen[entry.id] then
            campSeen[entry.id] = true
            campList[#campList + 1] = entry
        end
    end
    local campAdded = RingCustom(campRing)
    for _, itemID in ipairs(campAdded) do
        if not campHidden[itemID] and not campSeen[itemID] then
            campSeen[itemID] = true
            campList[#campList + 1] = MakeCustomEntry(campRing, itemID)
        end
    end

    local rootList, rootSeen = {}, {}
    local function AddRoot(entry)
        if not rootSeen[entry.id] then
            rootSeen[entry.id] = true
            rootList[#rootList + 1] = entry
        end
    end
    if bestFood then
        AddRoot({ id = bestFood, name = GetItemInfoCompat(bestFood) or ("Item " .. bestFood), kind = "plain" })
    end
    if bestDrink then
        AddRoot({ id = bestDrink, name = GetItemInfoCompat(bestDrink) or ("Item " .. bestDrink), kind = "plain" })
    end
    local rootAdded = RingCustom(rootRing)
    for _, itemID in ipairs(rootAdded) do
        if not rootHidden[itemID] then
            AddRoot(MakeCustomEntry(rootRing, itemID))
        end
    end

    return rootList, buffList, campList, bestFood, bestDrink
end

-- Pushes the slice list to OPie. Slice tokens stay stable per item ID, so
-- OPie keeps slice settings (like a chosen hotkey) when the ring changes.
-- Entries are either {id=, name=, kind=} item slices, or {nested=true} for
-- the nested ring slice. Returns true when every slice got an action slot;
-- false means an item action could not be created yet and the sync must be
-- retried, so the ring never gets stuck missing one slice.
local function SyncRing(ring, entries)
    local data = ring.data
    for k in pairs(data) do
        data[k] = nil
    end
    local n, complete = 0, true
    for _, entry in ipairs(entries) do
        local token, action, r, g, b
        if entry.nested then
            token, action = "MRiBuffFood", buffRing.nestedID
            r, g, b = 0.88, 0.66, 0.28
        else
            token = ring.tokenPrefix .. entry.id
            action = AB:GetActionSlot("item", entry.id)
            if entry.camp then
                r, g, b = CampColor(entry)
            else
                r, g, b = SliceColor(entry)
            end
        end
        if action then
            n = n + 1
            data[n], data[token] = token, action
        else
            -- Item data may still be loading. Leave the slice out now; the
            -- caller does not cache the ring signature, so a later Refresh
            -- retries the whole sync.
            complete = false
        end
        OPieUI:SetDisplayOptions(token, nil, nil, r, g, b)
    end
    if not ring.colID then
        ring.colID = AB:CreateActionSlot(nil, nil, "collection", data)
        OPie:SetRing(ring.key, ring.colID, { name = ring.title })
    else
        AB:UpdateActionSlot(ring.colID, data)
    end
    return complete
end

-- Removes the rings of the old FoodPie layouts, if they exist.
local function RemoveOldRings()
    pcall(OPie.SetRing, OPie, "FoodPieBuff")
    pcall(OPie.SetRing, OPie, "FoodPiePlain")
    pcall(OPie.SetRing, OPie, "FoodPieFoodDrink")
    pcall(OPie.SetRing, OPie, "FoodPieBuffFood")
end

local pending = false
local incomplete = false

-- True inside arenas and battlegrounds. The ring is not updated there.
local function IsPvPInstance()
    local kind = select(2, IsInInstance())
    return kind == "pvp" or kind == "arena"
end

local function Refresh()
    if IsPvPInstance() then
        -- Paused in PvP. The next zone change or combat end re-syncs it.
        pending = true
        return
    end
    if InCombatLockdown() then
        -- Secure frame work is not allowed in combat. Wait for it to end.
        pending = true
        return
    end
    pending = false
    local complete = true

    -- Only push updates when the item lists changed. Bag events fire often,
    -- and each update rewrites secure attributes.
    local rootItems, buffList, campList, bestFood, bestDrink = BuildRingLists()

    -- The buff ring must be registered before the root ring asks for its
    -- "ring" action slot, so create it first. If the slot lookup fails, the
    -- next Refresh tries again.
    if not buffRing.colID then
        buffRing.colID = AB:CreateActionSlot(nil, nil, "collection", buffRing.data)
        OPie:SetRing(buffRing.key, buffRing.colID, { name = buffRing.title })
    end
    if not buffRing.nestedID then
        buffRing.nestedID = AB:GetActionSlot("ring", buffRing.key)
    end

    -- One item type is shown once. If a buff food is also the best pick, it
    -- stays only in the root ring: two rings may not share slice tokens.
    local buffIds = {}
    for _, entry in ipairs(buffList) do
        buffIds[#buffIds + 1] = entry.id
    end
    local buffSig = table.concat(buffIds, ",")
    if buffSig ~= buffRing.lastSig then
        if SyncRing(buffRing, buffList) then
            buffRing.lastSig = buffSig
        else
            complete = false
        end
    end

    local rootSlices = {}
    for _, entry in ipairs(rootItems) do
        rootSlices[#rootSlices + 1] = entry
    end
    if buffRing.nestedID then
        rootSlices[#rootSlices + 1] = { nested = true }
    end
    local rootIds = {}
    for _, entry in ipairs(rootItems) do
        rootIds[#rootIds + 1] = entry.id
    end
    rootIds[#rootIds + 1] = buffRing.nestedID or 0
    local rootSig = table.concat(rootIds, ",")
    if rootSig ~= rootRing.lastSig then
        if SyncRing(rootRing, rootSlices) then
            rootRing.lastSig = rootSig
        else
            complete = false
        end
    end

    -- Camping ring: campfire kits first, then every camp feature in the bags.
    local campIds = {}
    for _, entry in ipairs(campList) do
        campIds[#campIds + 1] = entry.id
    end
    local campSig = table.concat(campIds, ",")
    if campSig ~= campRing.lastSig then
        if SyncRing(campRing, campList) then
            campRing.lastSig = campSig
        else
            complete = false
        end
    end

    -- Some slice did not fit yet (item data still loading); a timer retries.
    incomplete = not complete
end

-- Reports update errors in chat instead of failing silently.
local function SafeRefresh()
    local ok, err = pcall(Refresh)
    if not ok then
        print(CHAT_PREFIX .. "|cffff4040update error:|r " .. tostring(err))
        pending = false
    end
end

local frameEvents = CreateFrame("Frame")
frameEvents:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        frameEvents:UnregisterEvent("ADDON_LOADED")
        db = _G.MisketRingsDB or {}
        _G.MisketRingsDB = db
        -- Banked camping items show in the Camping ring by default, muted;
        -- /misket bankcamping toggles this.
        db.bankCamping = db.bankCamping ~= false
        NormalizeCustomData()
        RemoveOldRings()
        frameEvents:RegisterEvent("BAG_UPDATE_DELAYED")
        frameEvents:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        frameEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
        frameEvents:RegisterEvent("PLAYER_ENTERING_WORLD")
        frameEvents:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        frameEvents:RegisterEvent("PLAYER_LOGIN")
    elseif event == "BAG_UPDATE_DELAYED" or event == "GET_ITEM_INFO_RECEIVED"
        or event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        SafeRefresh()
    elseif event == "PLAYER_REGEN_ENABLED" and pending then
        SafeRefresh()
    elseif event == "PLAYER_LOGIN" then
        SafeRefresh()
    end
end)
frameEvents:RegisterEvent("ADDON_LOADED")

-- Self-heal: if a sync had to leave a slice out because item data was still
-- loading, retry once a second until every slice fits. Paused during combat
-- lockdown and in PvP zones, where Refresh defers anyway.
local retryWait = 0
frameEvents:SetScript("OnUpdate", function(_, elapsed)
    if not incomplete or InCombatLockdown() or IsPvPInstance() then
        return
    end
    retryWait = retryWait + elapsed
    if retryWait >= 1 then
        retryWait = 0
        SafeRefresh()
    end
end)

-- Customization commands -----------------------------------------------------

-- Resolves the item argument of add/remove: numeric ID, item link, or an
-- item name from any bag, bank, or the known camping item table.
local function ResolveItemArg(arg)
    if not arg or arg == "" then
        return nil
    end
    local id = tonumber(arg) or tonumber(arg:match("item:(%d+)"))
    if id then
        return id
    end
    local query = arg:lower()
    local exact, partial, seen = {}, {}, {}
    for bag = -2, math.max(BAG_COUNT, REAGENT_BAG, 13) do
        for slot = 1, BagSlots(bag) do
            local itemID = GetSlotItem(bag, slot)
            if itemID and not seen[itemID] then
                seen[itemID] = true
                local name = GetItemInfoCompat(itemID)
                if name then
                    local lname = name:lower()
                    if lname == query then
                        exact[#exact + 1] = itemID
                    elseif lname:find(query, 1, true) then
                        partial[#partial + 1] = itemID
                    end
                end
            end
        end
    end
    if #exact == 1 then
        return exact[1]
    end
    if #exact > 1 then
        return nil, exact
    end
    if #partial == 1 then
        return partial[1]
    end
    if #partial > 1 then
        return nil, partial
    end
    for _, entry in ipairs(CAMP_ITEMS) do
        if entry.name:lower() == query then
            return entry.id
        end
    end
    return nil
end

local function ItemLabel(itemID)
    return (GetItemInfoCompat(itemID) or ("Item " .. itemID)) .. " (" .. itemID .. ")"
end

local function ParseCustomArgs(rest)
    local ringArg, itemArg = rest:match("^(%S+)%s+(.+)$")
    return ResolveRing(ringArg), itemArg
end

local function FindRingEntry(ring, itemID)
    local rootList, buffList, campList = BuildRingLists()
    local list = ring == rootRing and rootList or ring == buffRing and buffList or campList
    for _, entry in ipairs(list) do
        if entry.id == itemID then
            return entry
        end
    end
end

local function PrintItemMatches(arg, matches)
    local labels = {}
    for i, itemID in ipairs(matches) do
        if i > 6 then
            labels[#labels + 1] = "..."
            break
        end
        labels[#labels + 1] = ItemLabel(itemID)
    end
    print(CHAT_PREFIX .. ('"%s" matches several items: %s. Use the item ID or a longer name.'):format(
        arg, table.concat(labels, ", ")))
end

local function PrintCustomUsage()
    print(CHAT_PREFIX .. "customize: /misket add <food|buff|camp> <item>")
    print(CHAT_PREFIX .. "        /misket remove <food|buff|camp> <item>")
    print(CHAT_PREFIX .. "<item> is an item ID, an item link, or a name from your bags. food = Food & Drink, buff = Buff Food, camp = Camping.")
    print(CHAT_PREFIX .. "/misket custom lists your changes; /misket reset [food|buff|camp] clears them.")
end

local function HandleCustomAdd(rest)
    local ring, itemArg = ParseCustomArgs(rest)
    if not ring or not itemArg then
        PrintCustomUsage()
        return
    end
    local itemID, matches = ResolveItemArg(itemArg)
    if not itemID then
        if matches then
            PrintItemMatches(itemArg, matches)
        else
            print(CHAT_PREFIX .. ('could not find item "%s". Use an item ID, an item link, or a name from your bags.'):format(itemArg))
        end
        return
    end
    local name = GetItemInfoCompat(itemID) or ("Item " .. itemID)
    local added, hidden = RingCustom(ring)
    if FindRingEntry(ring, itemID) then
        print(CHAT_PREFIX .. ("%s (%d) is already in %s."):format(name, itemID, ring.title))
        return
    end
    for i = #added, 1, -1 do
        if added[i] == itemID then
            table.remove(added, i)
        end
    end
    added[#added + 1] = itemID
    hidden[itemID] = nil
    ring.lastSig = ""
    SafeRefresh()
    print(CHAT_PREFIX .. ("added %s (%d) to %s."):format(name, itemID, ring.title))
end

local function HandleCustomRemove(rest)
    local ring, itemArg = ParseCustomArgs(rest)
    if not ring or not itemArg then
        PrintCustomUsage()
        return
    end
    local itemID, matches = ResolveItemArg(itemArg)
    if not itemID then
        if matches then
            PrintItemMatches(itemArg, matches)
        else
            print(CHAT_PREFIX .. ('could not find item "%s". Use an item ID, an item link, or a name from your bags.'):format(itemArg))
        end
        return
    end
    local name = GetItemInfoCompat(itemID) or ("Item " .. itemID)
    if not FindRingEntry(ring, itemID) then
        print(CHAT_PREFIX .. ("%s (%d) is not in %s."):format(name, itemID, ring.title))
        return
    end
    local added, hidden = RingCustom(ring)
    for i = #added, 1, -1 do
        if added[i] == itemID then
            table.remove(added, i)
        end
    end
    hidden[itemID] = true
    ring.lastSig = ""
    SafeRefresh()
    print(CHAT_PREFIX .. ("removed %s (%d) from %s. (/misket reset %s restores defaults.)"):format(
        name, itemID, ring.title, ring.id))
end

local function ResetCustomRing(ring)
    local added, hidden = RingCustom(ring)
    for i = #added, 1, -1 do
        added[i] = nil
    end
    for k in pairs(hidden) do
        hidden[k] = nil
    end
    ring.lastSig = ""
end

local function HandleCustomReset(rest)
    if rest and rest ~= "" then
        local ring = ResolveRing(rest)
        if not ring then
            print(CHAT_PREFIX .. ('unknown ring "%s". Use food, buff, or camp.'):format(rest))
            return
        end
        ResetCustomRing(ring)
        SafeRefresh()
        print(CHAT_PREFIX .. ("customizations cleared for %s."):format(ring.title))
        return
    end
    for _, ring in ipairs(ALL_RINGS) do
        ResetCustomRing(ring)
    end
    SafeRefresh()
    print(CHAT_PREFIX .. "all ring customizations cleared.")
end

local function HandleCustomList()
    local any = false
    for _, ring in ipairs(ALL_RINGS) do
        local added, hidden = RingCustom(ring)
        local parts = {}
        if #added > 0 then
            any = true
            local labels = {}
            for _, itemID in ipairs(added) do
                labels[#labels + 1] = ItemLabel(itemID)
            end
            parts[#parts + 1] = "added " .. table.concat(labels, ", ")
        end
        local hiddenLabels = {}
        for itemID in pairs(hidden) do
            hiddenLabels[#hiddenLabels + 1] = ItemLabel(itemID)
        end
        table.sort(hiddenLabels)
        if #hiddenLabels > 0 then
            any = true
            parts[#parts + 1] = "hidden " .. table.concat(hiddenLabels, ", ")
        end
        if #parts > 0 then
            print(CHAT_PREFIX .. ring.title .. ": " .. table.concat(parts, "; ") .. ".")
        end
    end
    if not any then
        print(CHAT_PREFIX .. "no customizations. Use /misket add or /misket remove (see /misket help).")
    end
end

-- /misket: quick look at what the rings hold right now.
-- /misket bankcamping: toggle whether camping items stored in the bank show
-- in the Camping ring (on by default, muted; usable only while at the bank).
-- /misket add|remove <food|buff|camp> <item>: customize ring contents.
-- /misket custom: list additions and removals. /misket reset [ring]: clear them.
-- /misket debug [name]: show the bag scan decision for each item. The filter
-- is a case-insensitive part of the item name or an item ID, for example
-- /misket debug tent or /misket debug 279960. With a filter the sweep also
-- covers the keyring and extra container indices, printing a slot count for
-- each, so a missing item shows which container it lives in.
SLASH_MISKETRINGS1 = "/misketrings"
SLASH_MISKETRINGS2 = "/misket"
SlashCmdList.MISKETRINGS = function(msg)
    local cmd, rest = "", ""
    if msg then
        msg = msg:match("^%s*(.-)%s*$") or ""
        cmd, rest = msg:match("^(%S+)%s*(.-)$")
        cmd = (cmd or ""):lower()
    end
    if cmd == "bankcamping" then
        db.bankCamping = not db.bankCamping
        campRing.lastSig = ""
        SafeRefresh()
        print(CHAT_PREFIX .. ("bank camping items are now %s in the Camping ring."):format(
            db.bankCamping and "shown (usable while at the bank)" or "hidden"))
        return
    end
    if cmd == "add" then
        HandleCustomAdd(rest)
        return
    end
    if cmd == "remove" then
        HandleCustomRemove(rest)
        return
    end
    if cmd == "custom" or cmd == "customize" then
        HandleCustomList()
        return
    end
    if cmd == "reset" then
        HandleCustomReset(rest)
        return
    end
    if cmd == "help" or cmd == "?" then
        PrintCustomUsage()
        return
    end
    if cmd == "debug" then
        local filter = rest ~= "" and rest:lower() or nil
        -- With a filter, sweep beyond the equipped bags too (keyring and the
        -- extra indices some clients use for reagent or bank bags) and print
        -- a slot count for every container, so a missing item shows where it
        -- lives. The filter matches item name or item ID: item names can
        -- still be loading right after a login.
        local firstBag, lastBag = 0, math.max(BAG_COUNT, REAGENT_BAG)
        if filter then
            firstBag, lastBag = -2, math.max(lastBag, 13)
        end
        for bag = firstBag, lastBag do
            local label = bag == -2 and "keyring" or bag == -1 and "bank storage"
                or bag == REAGENT_BAG and "reagent bag" or bag <= BAG_COUNT and "bag" or "bank bag"
            print(CHAT_PREFIX .. ("%s %d: %d slots."):format(label, bag, BagSlots(bag)))
            for slot = 1, BagSlots(bag) do
                local itemID = GetSlotItem(bag, slot)
                if itemID then
                    local name = GetItemInfoCompat(itemID) or ("Item " .. itemID)
                    if not filter or name:lower():find(filter, 1, true)
                        or tostring(itemID):find(filter, 1, true) then
                        local _, _, _, _, _, classID, subClass = GetItemInfoInstantCompat(itemID)
                        local spellName, spellID = GetItemSpellCompat(itemID)
                        local dur = spellID and HasDuration(spellID) and "yes" or "no"
                        local verdict = ClassifyItem(itemID) or ClassifyCampItem(itemID) or "not food"
                        local action = AB and AB:GetActionSlot("item", itemID) or nil
                        local owned = GetItemCountCompat(itemID) or 0
                        print(CHAT_PREFIX .. ("%s (%d), owned %d: class %s, type %s, spell %q, buff %s, verdict %s, action slot %s"):format(
                            name, itemID, owned, tostring(classID), tostring(subClass), tostring(spellName), dur, verdict, tostring(action)))
                    end
                end
            end
        end
        return
    end
    local rootList, buffList, campList, bestFood, bestDrink = BuildRingLists()
    local nameOf = bestFood and GetItemInfoCompat(bestFood) or "none"
    local drinkOf = bestDrink and GetItemInfoCompat(bestDrink) or "none"
    local rootName = select(1, OPie:GetRingInfo(rootRing.key))
    local buffName = select(1, OPie:GetRingInfo(buffRing.key))
    local campName = select(1, OPie:GetRingInfo(campRing.key))
    print(CHAT_PREFIX .. ("best food: %s, best drink: %s."):format(nameOf, drinkOf))
    print(CHAT_PREFIX .. ("ring %s (%s): %d slices, nested: %s."):format(
        rootName or rootRing.title .. " (not registered)", rootRing.key,
        rootRing.colID and #rootRing.data or 0, buffRing.key))
    print(CHAT_PREFIX .. ("nested ring %s (%s): %d slices."):format(
        buffName or buffRing.title .. " (not registered)", buffRing.key,
        buffRing.colID and #buffRing.data or 0))
    print(CHAT_PREFIX .. ("ring %s (%s): %d slices."):format(
        campName or campRing.title .. " (not registered)", campRing.key,
        campRing.colID and #campRing.data or 0))
    print(CHAT_PREFIX .. ("bank camping items: %s (/misket bankcamping toggles)."):format(
        db.bankCamping ~= false and "shown" or "hidden"))
end
