--[[
    X Bows. Adds bow and arrows with API.
    Copyright (C) 2026 SaKeL

    This library is free software; you can redistribute it and/or
    modify it under the terms of the GNU Lesser General Public
    License as published by the Free Software Foundation; either
    version 2.1 of the License, or (at your option) any later version.

    This library is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
    Lesser General Public License for more details.

    You should have received a copy of the GNU Lesser General Public
    License along with this library; if not, write to juraj.vajda@gmail.com
--]]

local S = core.get_translator(core.get_current_modname())

---Check if table contains value
---@param tbl table
---@param value string|number
---@return boolean
local function table_contains(tbl, value)
    for _, v in ipairs(tbl) do
        if v == value then
            return true
        end
    end

    return false
end

---Merge two tables with key/value pair
---@param t1 table
---@param t2 table
---@return table
local function mergeTables(t1, t2)
    for k, v in pairs(t2) do t1[k] = v end
    return t1
end

---@type XBows
XBows = {
    pvp = core.settings:get_bool('enable_pvp', true),
    creative = core.settings:get_bool('creative_mode', false),
    mesecons = core.get_modpath('mesecons'),
    playerphysics = core.get_modpath('playerphysics'),
    player_monoids = core.get_modpath('player_monoids'),
    pova = core.get_modpath('pova'),
    i3 = core.get_modpath('i3'),
    unified_inventory = core.get_modpath('unified_inventory'),
    u_skins = core.get_modpath('u_skins'),
    wardrobe = core.get_modpath('wardrobe'),
    _3d_armor = core.get_modpath('3d_armor'),
    skinsdb = core.get_modpath('skinsdb'),
    player_api = core.get_modpath('player_api'),
    x_enchanting = core.get_modpath('x_enchanting'),
    registered_bows = {},
    registered_arrows = {},
    registered_quivers = {},
    registered_particle_spawners = {},
    registered_entities = {},
    player_bow_sneak = {},
    arrow_velocity = 58,
    arrow_gravity = -19.62,
    settings = {
        x_bows_attach_arrows_to_entities = core.settings:get_bool('x_bows_attach_arrows_to_entities', true),
        x_bows_show_damage_numbers = core.settings:get_bool('x_bows_show_damage_numbers', false),
        x_bows_show_3d_quiver = core.settings:get_bool('x_bows_show_3d_quiver', false),
        x_bows_enable_arrow_wood= core.settings:get_bool('x_bows_enable_arrow_wood', true),
        x_bows_enable_arrow_stone= core.settings:get_bool('x_bows_enable_arrow_stone', true),
        x_bows_enable_arrow_bronze= core.settings:get_bool('x_bows_enable_arrow_bronze', true),
        x_bows_enable_arrow_steel= core.settings:get_bool('x_bows_enable_arrow_steel', true),
        x_bows_enable_arrow_mese= core.settings:get_bool('x_bows_enable_arrow_mese', true),
        x_bows_enable_arrow_diamond= core.settings:get_bool('x_bows_enable_arrow_diamond', true)
    },
    charge_sound_after_job = {},
    last_shot_time = {},
    fallback_quiver = not core.global_exists('sfinv')
        and not core.global_exists('unified_inventory')
        and not core.global_exists('i3')
}

XBows.__index = XBows

---@type XBowsQuiver
XBowsQuiver = {
    hud_item_ids = {},
    after_job = {},
    quiver_empty_state = {}
}
XBowsQuiver.__index = XBowsQuiver
setmetatable(XBowsQuiver, XBows)


---@type XBowsEntityDef
local XBowsEntityDef = {}
XBowsEntityDef.__index = XBowsEntityDef
setmetatable(XBowsEntityDef, XBows)

---create UUID
---@return string
function XBows.uuid()
    local template = 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'

    ---@diagnostic disable-next-line: redundant-return-value
    return string.gsub(template, '[xy]', function(c)
        local v = (c == 'x') and math.random(0, 0xf) or math.random(8, 0xb)
        return string.format('%x', v)
    end)
end

---Check if creative is enabled or if player has creative priv
---@param self XBows
---@param name string
---@return boolean
function XBows.is_creative(self, name)
    return self.creative or core.check_player_privs(name, { creative = true })
end

---Updates `allowed_ammunition` definition on already registered item, so MODs can add new ammunitions to this list.
---@param self XBows
---@param name string
---@param allowed_ammunition string[]
---@return nil
function XBows.update_bow_allowed_ammunition(self, name, allowed_ammunition)
    local _name = name:find(':') and name or ('x_bows:' .. name)
    local def = self.registered_bows[_name]

    if not def then
        return
    end

    local def_copy = table.copy(def)

    core.unregister_item(_name)
    core.unregister_item(_name .. '_semi_charged')
    core.unregister_item(_name .. '_charged')

    def_copy.custom.allowed_ammunition = def_copy.custom.allowed_ammunition or {}
    for _, v in ipairs(allowed_ammunition) do
        if not table_contains(def_copy.custom.allowed_ammunition, v) then
            table.insert(def_copy.custom.allowed_ammunition, v)
        end
    end

    local clean_name = name:find(':') and name:match(':(.+)$') or name
    self:register_bow(clean_name, def_copy, true)
end

---Reset charged bow to uncharged bow, this will return the arrow item to the inventory also
---@param self XBows
---@param player ObjectRef Player Ref
---@param includeWielded? boolean Will include reset for wielded bow also. default: `false`
---@return nil
function XBows.reset_charged_bow(self, player, includeWielded)
    local _includeWielded = includeWielded or false
    local inv = player:get_inventory()

    if not inv then
        return
    end

    if _includeWielded and self.charge_sound_after_job[player:get_player_name()] then
        for _, v in pairs(self.charge_sound_after_job[player:get_player_name()]) do
            v:cancel()
        end

        self.charge_sound_after_job[player:get_player_name()] = {}
    end

    local inv_list = inv:get_list('main')

    for i, st in ipairs(inv_list) do
        local st_name = st:get_name()
        local x_bows_registered_bow_def = self.registered_bows[st_name]
        local reset = _includeWielded or player:get_wield_index() ~= i

        if not st:is_empty()
            and x_bows_registered_bow_def
            and reset
            and core.get_item_group(st_name, 'bow_charged') ~= 0
        then
            local item_meta = st:get_meta()
            local arrow_data = core.deserialize(item_meta:get_string('arrow_itemstack_string'))
            local arrow_itemstack = arrow_data and ItemStack(arrow_data)
            local is_enchanted = item_meta:get_int('is_enchanted') == 1
            local is_infinity = false

            if is_enchanted then
                local enchantments = core.deserialize(item_meta:get_string('x_enchanting'))

                if enchantments and enchantments.infinity and enchantments.infinity.value > 0 then
                    is_infinity = true
                end
            end

            ---return arrow
            if arrow_itemstack and not arrow_itemstack:is_empty() and not self:is_creative(player:get_player_name()) and not is_infinity then
                local arrow_meta = arrow_itemstack:get_meta()
                local is_arrow_from_quiver = arrow_meta:get_int('is_arrow_from_quiver') ~= 0
                local quiver_id = arrow_meta:get_string('quiver_id')
                local returned = false

                if is_arrow_from_quiver and quiver_id ~= '' then
                    local detached_inv = XBowsQuiver:get_or_create_detached_inv(quiver_id, player:get_player_name())
                    if detached_inv and detached_inv:room_for_item('main', { name = arrow_itemstack:get_name() }) then
                        detached_inv:add_item('main', arrow_itemstack:get_name())
                        if XBowsQuiver:save(detached_inv, player, true) then
                            returned = true
                        else
                            -- Quiver not in player inventory; rollback detached inv so arrow returns to player
                            detached_inv:take_item('main', arrow_itemstack:get_name())
                            returned = false
                        end
                    end
                end

                if not returned then
                    if inv:room_for_item('x_bows:arrow_inv', { name = arrow_itemstack:get_name() }) then
                        -- Add arrow back to arrow inventory
                        inv:add_item('x_bows:arrow_inv', arrow_itemstack:get_name())
                    elseif inv:room_for_item('main', { name = arrow_itemstack:get_name() }) then
                        -- Add arrow back to main inventory
                        inv:add_item('main', arrow_itemstack:get_name())
                    else
                        -- Drop the arrow on the ground (no space in any inventory)
                        core.item_drop(
                            ItemStack({ name = arrow_itemstack:get_name(), count = 1 }),
                            player,
                            player:get_pos()
                        )
                    end
                end
            end

            --reset bow to uncharged bow
            local new_stack = ItemStack(st)
            new_stack:set_name(x_bows_registered_bow_def.custom.name)
            local new_meta = new_stack:get_meta()
            new_meta:set_string('arrow_itemstack_string', '')
            new_meta:set_string('time_load', '')

            XBows:set_wielditem_images(new_stack, new_stack:get_name())

            inv:set_stack('main', i, new_stack)
        end
    end
end

---Register bows
---@param self XBows
---@param name string
---@param def ItemDef | BowItemDefCustom
---@param override? boolean MOD everride
---@return boolean|nil
function XBows.register_bow(self, name, def, override)
    if name == nil or name == '' then
        return false
    end

    local mod_name = def.custom.mod_name or 'x_bows'
    def.custom.name = mod_name .. ':' .. name
    def.custom.name_semi_charged = mod_name .. ':' .. name .. '_semi_charged'
    def.custom.name_charged = mod_name .. ':' .. name .. '_charged'
    def.short_description = def.short_description
    def.description = override and def.short_description or (def.description or name)
    def.custom.uses = def.custom.uses or 150
    def.groups = mergeTables({ bow = 1, flammable = 1, enchantability = 1 }, def.groups or {})
    def.custom.groups_semi_charged = mergeTables(
        { bow_charged = 1, bow_semi_charged = 1, flammable = 1, not_in_creative_inventory = 1 },
        def.groups or {}
    )
    def.custom.groups_charged = mergeTables(
        { bow_charged = 1, flammable = 1, not_in_creative_inventory = 1 },
        def.groups or {}
    )
    def.custom.strength = def.custom.strength or self.arrow_velocity or 58
    def.custom.allowed_ammunition = def.custom.allowed_ammunition or nil
    def.custom.sound_load = def.custom.sound_load or 'x_bows_bow_load'
    def.custom.sound_hit = def.custom.sound_hit or 'x_bows_arrow_hit'
    def.custom.sound_shoot = def.custom.sound_shoot or 'x_bows_bow_shoot'
    def.custom.sound_shoot_crit = def.custom.sound_shoot_crit or 'x_bows_bow_shoot_crit'
    if def.custom.sound_loaded == nil then
        def.custom.sound_loaded = 'x_bows_bow_loaded'
    end
    def.custom.sound_semi_charged = def.custom.sound_semi_charged or nil
    def.custom.gravity = def.custom.gravity or self.arrow_gravity or -19.62
    def.custom.has_semi_charged = (def.custom.inventory_image_semi_charged ~= nil) or (name == 'bow_wood')

    if def.custom.crit_chance then
        def.description = def.description .. '\n' .. core.colorize('#00FF00', S('Critical Arrow Chance') .. ': '
            .. (1 / def.custom.crit_chance) * 100 .. '%')
    end

    def.description = def.description .. '\n' .. core.colorize('#00BFFF', S('Strength') .. ': '
        .. def.custom.strength)

    if def.custom.allowed_ammunition then
        local allowed_amm_desc = table.concat(def.custom.allowed_ammunition, '\n')

        if allowed_amm_desc ~= '' then
            def.description = def.description .. '\n' .. S('Allowed ammunition') .. ':\n' .. allowed_amm_desc
        else
            def.description = def.description .. '\n' .. S('Allowed ammunition') .. ': ' .. S('none')
        end
    end

    self.registered_bows[def.custom.name] = def
    self.registered_bows[def.custom.name_semi_charged] = def
    self.registered_bows[def.custom.name_charged] = def

    ---Tool capabilities with 0 fleshy damage for charged bows to prevent melee punches while aiming/shooting
    local charged_bow_tool_capabilities = {
        full_punch_interval = 2.0,
        max_drop_level = 0,
        groupcaps = {},
        damage_groups = { fleshy = 0 },
    }

    ---wield scales
    local base_wield_scale = def.wield_scale or def.custom.wield_scale or { x = 2, y = 2, z = 1.5 }
    local semi_charged_wield_scale = def.custom.wield_scale_semi_charged or base_wield_scale
    local charged_wield_scale = def.custom.wield_scale_charged or base_wield_scale

    ---not charged bow
    core.register_tool(override and ':' .. def.custom.name or def.custom.name, {
        description = def.description,
        inventory_image = def.inventory_image or 'x_bows_bow_wood.png',
        wield_image = def.wield_image or def.inventory_image,
        groups = def.groups,
        wield_scale = base_wield_scale,
        ---@param itemstack ItemStack
        ---@param placer ObjectRef|nil
        ---@param pointed_thing PointedThingDef
        ---@return ItemStack|nil
        on_place = function(itemstack, placer, pointed_thing)
            if placer then
                return self:load(itemstack, placer, pointed_thing)
            end
        end,
        ---@param itemstack ItemStack
        ---@param user ObjectRef|nil
        ---@param pointed_thing PointedThingDef
        ---@return ItemStack|nil
        on_secondary_use = function(itemstack, user, pointed_thing)
            if user then
                return self:load(itemstack, user, pointed_thing)
            end
        end
    })

    ---semi charged bow images (if semi-charged texture is not configured, fall back to charged texture)
    local default_semi_charged_image = (name == 'bow_wood') and 'x_bows_bow_wood_semi_charged.png'
        or (def.custom.inventory_image_charged or 'x_bows_bow_wood_charged.png')
    local semi_charged_inv_image = def.custom.inventory_image_semi_charged or default_semi_charged_image
    local semi_charged_wield_image = def.custom.wield_image_semi_charged
        or (def.custom.inventory_image_semi_charged and def.custom.inventory_image_semi_charged)
        or def.custom.wield_image_charged
        or def.wield_image
        or semi_charged_inv_image

    core.register_tool(override and ':' .. def.custom.name_semi_charged or def.custom.name_semi_charged, {
        description = def.description,
        inventory_image = semi_charged_inv_image,
        wield_image = semi_charged_wield_image,
        groups = def.custom.groups_semi_charged,
        wield_scale = semi_charged_wield_scale,
        range = 0,
        tool_capabilities = charged_bow_tool_capabilities,
        ---@param itemstack ItemStack
        ---@param user ObjectRef|nil
        ---@param pointed_thing PointedThingDef
        ---@return ItemStack|nil
        on_use = function(itemstack, user, pointed_thing)
            if user then
                return self:shoot(itemstack, user, pointed_thing)
            end
        end,
        ---@param itemstack ItemStack
        ---@param dropper ObjectRef|nil
        ---@param pos Vector
        ---@return ItemStack|nil
        on_drop = function(itemstack, dropper, pos)
            if dropper then
                local item_meta = itemstack:get_meta()
                local is_enchanted = item_meta:get_int('is_enchanted') == 1
                local is_infinity = false

                if is_enchanted then
                    local enchantments = core.deserialize(item_meta:get_string('x_enchanting'))

                    if enchantments and enchantments.infinity and enchantments.infinity.value > 0 then
                        is_infinity = true
                    end
                end

                if not is_infinity then
                    local arrow_data = core.deserialize(item_meta:get_string('arrow_itemstack_string'))
                    local arrow_itemstack = arrow_data and ItemStack(arrow_data)

                    ---return arrow
                    if arrow_itemstack and not arrow_itemstack:is_empty() and not self:is_creative(dropper:get_player_name()) then
                        core.item_drop(
                            ItemStack({ name = arrow_itemstack:get_name(), count = 1 }),
                            dropper,
                            { x = pos.x + 0.5, y = pos.y + 0.5, z = pos.z + 0.5 }
                        )
                    end
                end

                item_meta:set_string('arrow_itemstack_string', '')
                item_meta:set_string('time_load', '')
                itemstack:set_name(def.custom.name)

                XBows:set_wielditem_images(itemstack, def.custom.name)

                ---returns leftover itemstack
                return core.item_drop(itemstack, dropper, pos)
            end
        end
    })

    ---charged bow images
    local charged_inv_image = def.custom.inventory_image_charged or 'x_bows_bow_wood_charged.png'
    local charged_wield_image = def.custom.wield_image_charged or def.wield_image or charged_inv_image

    core.register_tool(override and ':' .. def.custom.name_charged or def.custom.name_charged, {
        description = def.description,
        inventory_image = charged_inv_image,
        wield_image = charged_wield_image,
        groups = def.custom.groups_charged,
        wield_scale = charged_wield_scale,
        range = 0,
        tool_capabilities = charged_bow_tool_capabilities,
        ---@param itemstack ItemStack
        ---@param user ObjectRef|nil
        ---@param pointed_thing PointedThingDef
        ---@return ItemStack|nil
        on_use = function(itemstack, user, pointed_thing)
            if user then
                return self:shoot(itemstack, user, pointed_thing)
            end
        end,
        ---@param itemstack ItemStack
        ---@param dropper ObjectRef|nil
        ---@param pos Vector
        ---@return ItemStack|nil
        on_drop = function(itemstack, dropper, pos)
            if dropper then
                local item_meta = itemstack:get_meta()
                local is_enchanted = item_meta:get_int('is_enchanted') == 1
                local is_infinity = false

                if is_enchanted then
                    local enchantments = core.deserialize(item_meta:get_string('x_enchanting'))

                    if enchantments and enchantments.infinity and enchantments.infinity.value > 0 then
                        is_infinity = true
                    end
                end

                if not is_infinity then
                    local arrow_data = core.deserialize(item_meta:get_string('arrow_itemstack_string'))
                    local arrow_itemstack = arrow_data and ItemStack(arrow_data)

                    ---return arrow
                    if arrow_itemstack and not arrow_itemstack:is_empty() and not self:is_creative(dropper:get_player_name()) then
                        core.item_drop(
                            ItemStack({ name = arrow_itemstack:get_name(), count = 1 }),
                            dropper,
                            { x = pos.x + 0.5, y = pos.y + 0.5, z = pos.z + 0.5 }
                        )
                    end
                end

                item_meta:set_string('arrow_itemstack_string', '')
                item_meta:set_string('time_load', '')
                itemstack:set_name(def.custom.name)

                XBows:set_wielditem_images(itemstack, def.custom.name)

                ---returns leftover itemstack
                return core.item_drop(itemstack, dropper, pos)
            end
        end
    })

    ---recipes
    if def.custom.recipe then
        core.register_craft({
            output = def.custom.name,
            recipe = def.custom.recipe
        })
    end

    ---fuel recipe
    if def.custom.fuel_burntime then
        core.register_craft({
            type = 'fuel',
            recipe = def.custom.name,
            burntime = def.custom.fuel_burntime,
        })
    end
end

---Register arrows
---@param self XBows
---@param name string
---@param def ItemDef | ArrowItemDefCustom
---@return boolean|nil
function XBows.register_arrow(self, name, def)
    if name == nil or name == '' then
        return false
    end

    local mod_name = def.custom.mod_name or 'x_bows'
    def.custom.name = mod_name .. ':' .. name
    def.description = def.description or name
    def.short_description = def.short_description or name
    def.custom.tool_capabilities = def.custom.tool_capabilities or {
        full_punch_interval = 1,
        max_drop_level = 0,
        damage_groups = { fleshy = 2 }
    }
    def.custom.description_abilities = core.colorize('#00FF00', S('Damage') .. ': '
        .. def.custom.tool_capabilities.damage_groups.fleshy) .. '\n' .. core.colorize('#00BFFF', S('Charge Time') .. ': '
        .. def.custom.tool_capabilities.full_punch_interval .. 's')
    def.groups = mergeTables({ arrow = 1, flammable = 1 }, def.groups or {})
    def.custom.particle_effect = def.custom.particle_effect or 'arrow'
    def.custom.particle_effect_crit = def.custom.particle_effect_crit or 'arrow_crit'
    def.custom.particle_effect_fast = def.custom.particle_effect_fast or 'arrow_fast'
    def.custom.projectile_entity = def.custom.projectile_entity or 'x_bows:arrow_entity'
    def.custom.on_hit_node = def.custom.on_hit_node or nil
    def.custom.on_hit_entity = def.custom.on_hit_entity or nil
    def.custom.on_hit_player = def.custom.on_hit_player or nil
    def.custom.on_after_activate = def.custom.on_after_activate or nil

    self.registered_arrows[def.custom.name] = def

    core.register_craftitem(def.custom.name, {
        description = def.description .. '\n' .. def.custom.description_abilities,
        short_description = def.short_description,
        inventory_image = def.inventory_image,
        groups = def.groups
    })

    ---recipes
    if def.custom.recipe then
        core.register_craft({
            output = def.custom.name .. ' ' .. (def.custom.craft_count or 4),
            recipe = def.custom.recipe
        })
    end

    ---fuel recipe
    if def.custom.fuel_burntime then
        core.register_craft({
            type = 'fuel',
            recipe = def.custom.name,
            burntime = def.custom.fuel_burntime,
        })
    end
end

---Register quivers
---@param self XBows
---@param name string
---@param def ItemDef | QuiverItemDefCustom
---@return boolean|nil
function XBows.register_quiver(self, name, def)
    if name == nil or name == '' then
        return false
    end

    def.custom.name = 'x_bows:' .. name
    def.custom.name_open = 'x_bows:' .. name .. '_open'
    def.description = def.description or name
    def.short_description = def.short_description or name
    def.groups = mergeTables({ quiver = 1, flammable = 1 }, def.groups or {})
    def.custom.groups_charged = mergeTables({
            quiver = 1, quiver_open = 1, flammable = 1, not_in_creative_inventory = 1
        },
        def.groups or {}
    )

    if def.custom.faster_arrows then
        def.description = def.description .. '\n' .. core.colorize('#00FF00', S('Faster Arrows') ..
            ': ' .. (1 / def.custom.faster_arrows) * 100 .. '%')
        def.short_description = def.short_description .. '\n' .. core.colorize('#00FF00', S('Faster Arrows') ..
            ': ' .. (1 / def.custom.faster_arrows) * 100 .. '%')
    end

    if def.custom.add_damage then
        def.description = def.description .. '\n' .. core.colorize('#FF8080', S('Arrow Damage') ..
            ': +' .. def.custom.add_damage)
        def.short_description = def.short_description .. '\n' .. core.colorize('#FF8080', S('Arrow Damage') ..
            ': +' .. def.custom.add_damage)
    end

    self.registered_quivers[def.custom.name] = def
    self.registered_quivers[def.custom.name_open] = def

    ---closed quiver
    core.register_tool(def.custom.name, {
        description = def.description,
        short_description = def.short_description,
        inventory_image = def.inventory_image or 'x_bows_quiver.png',
        wield_image = def.wield_image or 'x_bows_quiver.png',
        groups = def.groups,
        wield_scale = { x = 2, y = 2, z = 1 },
        ---@param itemstack ItemStack
        ---@param user ObjectRef|nil
        ---@param pointed_thing PointedThingDef
        ---@return ItemStack|nil
        on_secondary_use = function(itemstack, user, pointed_thing)
            if user then
                return self:open_quiver(itemstack, user)
            end
        end,
        ---@param itemstack ItemStack
        ---@param placer ObjectRef
        ---@param pointed_thing PointedThingDef
        ---@return ItemStack|nil
        on_place = function(itemstack, placer, pointed_thing)
            if pointed_thing.under then
                local node = core.get_node(pointed_thing.under)
                local node_def = core.registered_nodes[node.name]

                if node_def and node_def.on_rightclick then
                    return node_def.on_rightclick(pointed_thing.under, node, placer, itemstack, pointed_thing)
                end
            end

            return self:open_quiver(itemstack, placer)
        end
    })

    ---open quiver
    core.register_tool(def.custom.name_open, {
        description = def.description,
        short_description = def.short_description,
        inventory_image = def.custom.inventory_image_open or 'x_bows_quiver_open.png',
        wield_image = def.custom.wield_image_open or 'x_bows_quiver_open.png',
        groups = def.custom.groups_charged,
        wield_scale = { x = 2, y = 2, z = 1 },
        ---@param itemstack ItemStack
        ---@param user ObjectRef|nil
        ---@param pointed_thing PointedThingDef
        ---@return ItemStack|nil
        on_secondary_use = function(itemstack, user, pointed_thing)
            if user then
                return self:open_quiver(itemstack, user)
            end
        end,
        ---@param itemstack ItemStack
        ---@param placer ObjectRef
        ---@param pointed_thing PointedThingDef
        ---@return ItemStack|nil
        on_place = function(itemstack, placer, pointed_thing)
            if pointed_thing.under then
                local node = core.get_node(pointed_thing.under)
                local node_def = core.registered_nodes[node.name]

                if node_def and node_def.on_rightclick then
                    return node_def.on_rightclick(pointed_thing.under, node, placer, itemstack, pointed_thing)
                end
            end

            return self:open_quiver(itemstack, placer)
        end,
        ---@param itemstack ItemStack
        ---@param dropper ObjectRef|nil
        ---@param pos Vector
        ---@return ItemStack
        on_drop = function(itemstack, dropper, pos)
            if not dropper then
                return itemstack
            end

            local replace_item = XBowsQuiver:get_replacement_item(itemstack, 'x_bows:quiver')
            return core.item_drop(replace_item, dropper, pos)
        end
    })

    ---recipes
    if def.custom.recipe then
        core.register_craft({
            output = def.custom.name,
            recipe = def.custom.recipe
        })
    end

    ---fuel recipe
    if def.custom.fuel_burntime then
        core.register_craft({
            type = 'fuel',
            recipe = def.custom.name,
            burntime = def.custom.fuel_burntime,
        })
    end
end

function XBows.set_wielditem_images(self, wielditem, bow_name)
    local wielded_item_meta = wielditem:get_meta()
    local is_enchanted = wielded_item_meta:get_int('is_enchanted') == 1

    if not is_enchanted or not XBows.x_enchanting or not core.global_exists('XEnchanting')
        or not XEnchanting.get_glint_texture_modifier
    then
        return
    end

    -- Inventory Image
    local inventory_image_charged = (core.registered_tools[bow_name] or {}).inventory_image
    local inventory_image_meta = wielded_item_meta:get_string('inventory_image')

    -- Only replace (fix) image when meta image was set
    if inventory_image_meta ~= ''
        and inventory_image_charged
        and inventory_image_charged ~= ''
    then
        wielded_item_meta:set_string('inventory_image', XEnchanting:get_glint_texture_modifier(inventory_image_charged))
    end

    -- Wield Image
    local wield_image_charged = (core.registered_tools[bow_name] or {}).wield_image
    local wield_image_meta = wielded_item_meta:get_string('wield_image')

    -- Only replace (fix) image when meta image was set
    if wield_image_meta ~= ''
        and wield_image_charged
        and wield_image_charged ~= ''
    then
        wielded_item_meta:set_string('wield_image', XEnchanting:get_glint_texture_modifier(wield_image_charged))
    end
end

---Load bow
---@param self XBows
---@param itemstack ItemStack
---@param user ObjectRef
---@param pointed_thing PointedThingDef
---@return ItemStack
function XBows.load(self, itemstack, user, pointed_thing)
    local player_name = user:get_player_name()
    local inv = user:get_inventory() --[[@as InvRef]]
    local bow_name = itemstack:get_name()
    local bow_def = self.registered_bows[bow_name]
    ---@alias ItemStackArrows {["stack"]: ItemStack, ["list"]: string, ["idx"]: number|integer}[]
    ---@type ItemStackArrows
    local itemstack_arrows = {}

    local bow_item_meta = itemstack:get_meta()
    local bow_enchantments = core.deserialize(bow_item_meta:get_string('x_enchanting'))
    local is_infinity = bow_enchantments and bow_enchantments.infinity and bow_enchantments.infinity.value > 0

    ---trigger right click event if pointed item has one
    if pointed_thing.under then
        local node = core.get_node(pointed_thing.under)
        local node_def = core.registered_nodes[node.name]

        if node_def and node_def.on_rightclick then
            return node_def.on_rightclick(pointed_thing.under, node, user, itemstack, pointed_thing)
        end
    end

    ---find itemstack arrow in quiver
    local quiver_result = XBowsQuiver:get_itemstack_arrow_from_quiver(user)
    local itemstack_arrow = quiver_result.found_arrow_stack

    if itemstack_arrow then
        ---we got arrow from quiver
        local itemstack_arrow_meta = itemstack_arrow:get_meta()

        itemstack_arrow_meta:set_int('is_arrow_from_quiver', 1)
        itemstack_arrow_meta:set_int('found_arrow_stack_idx', quiver_result.found_arrow_stack_idx)
        itemstack_arrow_meta:set_string('quiver_name', quiver_result.quiver_name)
        itemstack_arrow_meta:set_string('quiver_id', quiver_result.quiver_id)
    else
        if not inv:is_empty('x_bows:arrow_inv') then
            XBowsQuiver:udate_or_create_hud(user, inv:get_list('x_bows:arrow_inv'))
        else
            ---no ammo (fake stack)
            XBowsQuiver:udate_or_create_hud(user, {
                ItemStack({ name = 'x_bows:no_ammo' })
            })
        end

        ---find itemstack arrow in players inventory
        local arrow_stack = inv:get_stack('x_bows:arrow_inv', 1)
        local is_allowed_ammunition = self:is_allowed_ammunition(bow_name, arrow_stack:get_name())

        if self.registered_arrows[arrow_stack:get_name()] and is_allowed_ammunition then
            table.insert(itemstack_arrows, { stack = arrow_stack, list = 'x_bows:arrow_inv', idx = 1 })
        end

        ---if everything else fails
        if self.fallback_quiver then
            local inv_list = inv:get_list('main')

            for i, st in ipairs(inv_list) do
                local st_name = st:get_name()

                if not st:is_empty() and self.registered_arrows[st_name] then
                    local _is_allowed_ammunition = self:is_allowed_ammunition(bow_name, st_name)

                    if _is_allowed_ammunition then
                        table.insert(itemstack_arrows, { stack = st, list = 'main', idx = i })
                    end
                end
            end
        end

        -- take 1st found arrow in the list
        itemstack_arrow = #itemstack_arrows > 0 and itemstack_arrows[1].stack or nil
    end

    if itemstack_arrow and bow_def then
        local _tool_capabilities = self.registered_arrows[itemstack_arrow:get_name()].custom.tool_capabilities
        local charge_time = bow_def.custom.charge_time
            or (_tool_capabilities.full_punch_interval * (bow_def.custom.charge_multiplier or 1.0))

        ---stop previous charged sound after job
        if self.charge_sound_after_job[player_name] then
            for _, v in pairs(self.charge_sound_after_job[player_name]) do
                v:cancel()
            end

            self.charge_sound_after_job[player_name] = {}
        else
            self.charge_sound_after_job[player_name] = {}
        end

        ---@param v_player_name string
        ---@param v_bow_name string
        ---@param v_itemstack_arrow ItemStack
        ---@param v_inv InvRef
        ---@param v_itemstack_arrows ItemStackArrows
        core.after(0, function(v_player_name, v_bow_name, v_itemstack_arrow, v_inv, v_itemstack_arrows)
            local v_user = core.get_player_by_name(v_player_name)
            if not v_user or not v_user:is_valid() then
                return
            end

            local wielded_item = v_user:get_wielded_item()

            if wielded_item:get_name() == v_bow_name then
                local wielded_item_meta = wielded_item:get_meta()
                local v_itemstack_arrow_meta = v_itemstack_arrow:get_meta()
                local arrow_taken = false

                if self:is_creative(v_player_name) or is_infinity then
                    arrow_taken = true
                else
                    if v_itemstack_arrow_meta:get_int('is_arrow_from_quiver') == 1 then
                        local q_id = v_itemstack_arrow_meta:get_string('quiver_id')
                        local q_idx = v_itemstack_arrow_meta:get_int('found_arrow_stack_idx')
                        local detached_inv = XBowsQuiver:get_or_create_detached_inv(q_id, v_player_name)
                        if detached_inv then
                            local q_st = detached_inv:get_stack('main', q_idx)
                            if q_st:get_name() == v_itemstack_arrow:get_name() and not q_st:is_empty() then
                                q_st:take_item()
                                detached_inv:set_stack('main', q_idx, q_st)
                                if XBowsQuiver:save(detached_inv, v_user, true) then
                                    arrow_taken = true
                                else
                                    -- Rollback detached inv if quiver wasn't found in inventory
                                    q_st:set_count(q_st:get_count() + 1)
                                    detached_inv:set_stack('main', q_idx, q_st)
                                end
                            else
                                for k, st in ipairs(detached_inv:get_list('main')) do
                                    if st:get_name() == v_itemstack_arrow:get_name() and not st:is_empty() then
                                        st:take_item()
                                        detached_inv:set_stack('main', k, st)
                                        if XBowsQuiver:save(detached_inv, v_user, true) then
                                            arrow_taken = true
                                        else
                                            st:set_count(st:get_count() + 1)
                                            detached_inv:set_stack('main', k, st)
                                        end
                                        break
                                    end
                                end
                            end
                        end
                    elseif #v_itemstack_arrows > 0 then
                        local src_list = v_itemstack_arrows[1].list or 'x_bows:arrow_inv'
                        local src_idx = v_itemstack_arrows[1].idx or 1
                        local cur_st = v_inv:get_stack(src_list, src_idx)
                        if cur_st:get_name() == v_itemstack_arrow:get_name() and not cur_st:is_empty() then
                            cur_st:take_item()
                            v_inv:set_stack(src_list, src_idx, cur_st)
                            arrow_taken = true
                        else
                            for k, st in ipairs(v_inv:get_list(src_list)) do
                                if st:get_name() == v_itemstack_arrow:get_name() and not st:is_empty() then
                                    st:take_item()
                                    v_inv:set_stack(src_list, k, st)
                                    arrow_taken = true
                                    break
                                end
                            end
                        end
                    end
                end

                if not arrow_taken then
                    return
                end

                wielded_item_meta:set_string('arrow_itemstack_string', core.serialize(v_itemstack_arrow:to_table()))
                wielded_item_meta:set_string('time_load', tostring(core.get_us_time()))

                wielded_item:set_name(v_bow_name .. '_semi_charged')

                XBows:set_wielditem_images(wielded_item, v_bow_name .. '_semi_charged')

                v_user:set_wielded_item(wielded_item, true)

                if bow_def.custom.sound_semi_charged and bow_def.custom.sound_semi_charged ~= '' then
                    core.sound_play({
                        name = bow_def.custom.sound_semi_charged,
                        gain = 0.6
                    }, {
                        to_player = v_player_name,
                        pitch = math.random(7, 13) / 10,
                        object = v_user
                    }, true)
                end
            end
        end, player_name, bow_name, itemstack_arrow, inv, itemstack_arrows)

        ---transition from semi-charged to fully charged and play sound when charge reaches full punch interval
        table.insert(self.charge_sound_after_job[player_name], core.after(charge_time,
            function(v_player_name, v_bow_name)
                local v_user = core.get_player_by_name(v_player_name)
                if not v_user or not v_user:is_valid() then
                    return
                end

                local wielded_item = v_user:get_wielded_item()
                local wielded_item_name = wielded_item:get_name()

                if wielded_item_name == v_bow_name .. '_semi_charged' then
                    local new_stack = ItemStack(wielded_item)
                    new_stack:set_name(v_bow_name .. '_charged')

                    XBows:set_wielditem_images(new_stack, new_stack:get_name())

                    v_user:set_wielded_item(new_stack, true)

                    local sound_loaded = bow_def.custom.sound_loaded
                    if sound_loaded and sound_loaded ~= '' then
                        core.sound_play({
                            name = sound_loaded,
                            gain = 0.6
                        }, {
                            to_player = v_player_name,
                            pitch = math.random(7, 13) / 10,
                            object = v_user
                        }, true)
                    end
                end
            end, player_name, bow_name))

        core.sound_play({
            name = bow_def.custom.sound_load,
            gain = 0.6
        }, {
            to_player = player_name,
            pitch = math.random(7, 13) / 10,
        }, true)

        return itemstack
    end

    return itemstack
end

---Shoot bow
---@param self XBows
---@param itemstack ItemStack
---@param user ObjectRef
---@param pointed_thing? PointedThingDef
---@return ItemStack
function XBows.shoot(self, itemstack, user, pointed_thing)
    local time_shoot = core.get_us_time()
    if user and user:is_player() then
        self.last_shot_time = self.last_shot_time or {}
        self.last_shot_time[user:get_player_name()] = time_shoot
    end
    local meta = itemstack:get_meta()
    local time_load = tonumber(meta:get_string('time_load'))
    local tflp = (time_shoot - time_load) / 1000000
    ---@type ItemStack
    local arrow_itemstack = ItemStack(core.deserialize(meta:get_string('arrow_itemstack_string')))

    if arrow_itemstack:is_empty() then
        return itemstack
    end

    local arrow_itemstack_meta = arrow_itemstack:get_meta()
    local arrow_name = arrow_itemstack:get_name()
    local is_arrow_from_quiver = arrow_itemstack_meta:get_int('is_arrow_from_quiver')
    local quiver_name = arrow_itemstack_meta:get_string('quiver_name')
    local found_arrow_stack_idx = arrow_itemstack_meta:get_int('found_arrow_stack_idx')
    local quiver_id = arrow_itemstack_meta:get_string('quiver_id')

    ---Handle HUD and 3d Quiver
    if is_arrow_from_quiver == 1 and quiver_id ~= '' then
        local detached_inv = XBowsQuiver:get_or_create_detached_inv(
            quiver_id,
            user:get_player_name()
        )

        if detached_inv then
            XBowsQuiver:udate_or_create_hud(user, detached_inv:get_list('main'), found_arrow_stack_idx)

            if detached_inv:is_empty('main') then
                XBowsQuiver:show_3d_quiver(user, { is_empty = true })
            else
                XBowsQuiver:show_3d_quiver(user)
            end
        end
    else
        local inv = user:get_inventory() --[[@as InvRef]]
        if not inv:is_empty('x_bows:arrow_inv') then
            XBowsQuiver:udate_or_create_hud(user, inv:get_list('x_bows:arrow_inv'))
        else
            ---no ammo (fake stack just for the HUD)
            XBowsQuiver:udate_or_create_hud(user, {
                ItemStack({ name = 'x_bows:no_ammo' })
            })
        end
    end

    local x_bows_registered_arrow_def = self.registered_arrows[arrow_name]

    if not x_bows_registered_arrow_def then
        return itemstack
    end

    local bow_name_charged = itemstack:get_name()
    ---Bow
    local x_bows_registered_bow_charged_def = self.registered_bows[bow_name_charged]
    local bow_name = x_bows_registered_bow_charged_def.custom.name
    local uses = x_bows_registered_bow_charged_def.custom.uses
    local crit_chance = x_bows_registered_bow_charged_def.custom.crit_chance
    ---Arrow
    local projectile_entity = x_bows_registered_arrow_def.custom.projectile_entity
    ---Quiver
    local x_bows_registered_quiver_def = self.registered_quivers[quiver_name]

    local _tool_capabilities = x_bows_registered_arrow_def.custom.tool_capabilities
    local quiver_xbows_def = x_bows_registered_quiver_def

    local bow_charge_time = x_bows_registered_bow_charged_def.custom.charge_time
        or (_tool_capabilities.full_punch_interval * (x_bows_registered_bow_charged_def.custom.charge_multiplier or 1.0))

    local eff_tool_capabilities = _tool_capabilities
    if bow_charge_time ~= _tool_capabilities.full_punch_interval then
        eff_tool_capabilities = table.copy(_tool_capabilities)
        eff_tool_capabilities.full_punch_interval = bow_charge_time
    end

    ---X Enchanting
    local x_enchanting = core.deserialize(meta:get_string('x_enchanting')) or {}

    local is_creative_user = self:is_creative(user:get_player_name())

    ---@type EnityStaticDataAttrDef
    local staticdata = {
        _arrow_name = arrow_name,
        _bow_name = bow_name,
        _user_name = user:get_player_name(),
        _player_look_dir = user:get_look_dir(),
        _is_critical_hit = false,
        _is_creative = is_creative_user,
        _tool_capabilities = eff_tool_capabilities,
        _tflp = tflp,
        _add_damage = 0,
        _x_enchanting = x_enchanting
    }

    ---crits, only on full charge interval
    if crit_chance and crit_chance > 1 and tflp >= bow_charge_time then
        if math.random(1, crit_chance) == 1 then
            staticdata._is_critical_hit = true
        end
    end

    ---speed multiply
    if quiver_xbows_def and quiver_xbows_def.custom.faster_arrows and quiver_xbows_def.custom.faster_arrows > 1 then
        staticdata._faster_arrows_multiplier = quiver_xbows_def.custom.faster_arrows
    end

    ---add quiver damage
    if quiver_xbows_def and quiver_xbows_def.custom.add_damage and quiver_xbows_def.custom.add_damage > 0 then
        staticdata._add_damage = staticdata._add_damage + quiver_xbows_def.custom.add_damage
    end

    ---sound
    local sound_name = x_bows_registered_bow_charged_def.custom.sound_shoot
    if staticdata._is_critical_hit then
        sound_name = x_bows_registered_bow_charged_def.custom.sound_shoot_crit
    end

    -- remove arrow meta to prevent multiple shots while waiting for async `after`
    meta:set_string('arrow_itemstack_string', '')
    meta:set_string('time_load', '')

    ---stop previous charged sound/transition jobs
    local player_name = user:get_player_name()
    if self.charge_sound_after_job[player_name] then
        for _, v in pairs(self.charge_sound_after_job[player_name]) do
            v:cancel()
        end

        self.charge_sound_after_job[player_name] = {}
    end

    ---stop punching close objects/nodes when shooting
    local function revert_bow_after_shot(step)
        local player = core.get_player_by_name(player_name)
        if not player or not player:is_valid() then
            return
        end

        step = (step or 0) + 1
        local controls = player:get_player_control()

        -- If player is still holding LMB/dig, wait until they release it
        -- because charged bow has range=0 and cannot melee punch close objects/nodes.
        -- Once released (or after fallback max timeout), safely revert to uncharged bow.
        if controls and (controls.LMB or controls.dig) and step < 16 then
            core.after(0.05, revert_bow_after_shot, step)
            return
        end

        local wield_item = player:get_wielded_item()
        local current_name = wield_item:get_name()

        if wield_item:get_count() > 0
            and (current_name == bow_name .. '_charged' or current_name == bow_name .. '_semi_charged')
        then
            local new_stack = ItemStack(wield_item)
            new_stack:set_name(bow_name)

            XBows:set_wielditem_images(new_stack, bow_name)

            player:set_wielded_item(new_stack, true)
        end
    end

    core.after(0.15, revert_bow_after_shot)

    local player_pos = user:get_pos()
    local obj = core.add_entity(
        {
            x = player_pos.x,
            y = player_pos.y + 1.5,
            z = player_pos.z
        },
        projectile_entity,
        core.serialize(staticdata)
    )

    if not obj then
        return itemstack
    end

    core.sound_play({
        name = sound_name,
        gain = 0.3,
    }, {
        pos = user:get_pos(),
        max_hear_distance = 10,
        pitch = math.random(7, 13) / 10,
    }, true)

    if not self:is_creative(user:get_player_name()) then
        local final_uses = uses
        if x_enchanting and x_enchanting.unbreaking and x_enchanting.unbreaking.value > 0 then
            final_uses = uses + (uses * (x_enchanting.unbreaking.value / 100.0))
        end
        itemstack:add_wear(65535 / final_uses)
    end

    if itemstack:get_count() == 0 then
        core.sound_play('default_tool_breaks', {
            gain = 0.3,
            pos = user:get_pos(),
            max_hear_distance = 10
        })
    end

    return itemstack
end

---Add new particle to XBow registration
---@param self XBows
---@param name string
---@param def ParticlespawnerDef|ParticlespawnerDefCustom
---@return nil
function XBows.register_particle_effect(self, name, def)
    if self.registered_particle_spawners[name] then
        core.log('warning', 'Particle effect "' .. name .. '" already exists and will not be overwritten.')
        return
    end

    self.registered_particle_spawners[name] = def
end

---Get particle effect from registered spawners table
---@param self XBows
---@param name string
---@param pos Vector|nil
---@param attached ObjectRef|nil
---@return number|boolean
function XBows.get_particle_effect_for_arrow(self, name, pos, attached)
    local orig_def = self.registered_particle_spawners[name]

    if not orig_def then
        core.log('warning', 'Particle effect "' .. name .. '" is not registered.')
        return false
    end

    local def = table.copy(orig_def)
    def.custom = def.custom or {}

    if attached then
        def.attached = attached
        def.time = 0
        def.amount = orig_def.amount or 12
    else
        pos = pos or vector.new(0, 0, 0)
        def.minpos = def.custom.minpos and vector.add(pos, def.custom.minpos) or pos
        def.maxpos = def.custom.maxpos and vector.add(pos, def.custom.maxpos) or pos
        if def.pos and type(def.pos) == 'table' and def.pos.min and def.pos.max then
            def.pos = {
                min = vector.add(pos, def.pos.min),
                max = vector.add(pos, def.pos.max)
            }
        end
    end

    return core.add_particlespawner(def--[[@as ParticlespawnerDef]] )
end

---Check if ammunition is allowed to charge this weapon
---@param self XBows
---@param weapon_name string
---@param ammo_name string
---@return boolean
function XBows.is_allowed_ammunition(self, weapon_name, ammo_name)
    local x_bows_weapon_def = self.registered_bows[weapon_name]

    if not x_bows_weapon_def then
        return false
    end

    if not x_bows_weapon_def.custom.allowed_ammunition then
        return true
    end

    if #x_bows_weapon_def.custom.allowed_ammunition == 0 then
        return false
    end

    return table_contains(x_bows_weapon_def.custom.allowed_ammunition, ammo_name)
end

----
--- ENTITY API
----

---Gets total armor level from 3d armor
---@param player ObjectRef
---@return integer
local function get_3d_armor_armor(player)
    local armor_total = 0

    if not player:is_player() or not core.get_modpath('3d_armor') or not armor.def[player:get_player_name()] then
        return armor_total
    end

    armor_total = armor.def[player:get_player_name()].level

    return armor_total
end

---Limits number `x` between `min` and `max` values
---@param x integer
---@param min integer
---@param max integer
---@return integer
local function limit(x, min, max)
    return math.min(math.max(x, min), max)
end

---Function receive a "luaentity" table as `self`. Called when the object is instantiated.
---@param self EntityDef|EntityDefCustom|XBows
---@param selfObj EnityCustomAttrDef
---@param staticdata string
---@param dtime_s? integer|number
---@return nil
function XBowsEntityDef.on_activate(self, selfObj, staticdata, dtime_s)
    if not selfObj or not staticdata or staticdata == '' then
        selfObj.object:remove()
        return
    end

    local _staticdata = core.deserialize(staticdata) --[[@as EnityStaticDataAttrDef]]

    -- set/reset - do not inherit from previous entity table
    selfObj._velocity = { x = 0, y = 0, z = 0 }
    selfObj._old_pos = nil
    selfObj._attached = false
    selfObj._attached_to = {
        type = '',
        pos = nil
    }
    selfObj._has_particles = false
    selfObj._lifetimer = 60
    selfObj._nodechecktimer = 0.5
    selfObj._is_drowning = false
    selfObj._in_liquid = false
    selfObj._shot_from_pos = selfObj.object:get_pos()
    selfObj._arrow_name = _staticdata._arrow_name
    selfObj._bow_name = _staticdata._bow_name
    selfObj._user_name = _staticdata._user_name
    selfObj._user = core.get_player_by_name(_staticdata._user_name)
    selfObj._tflp = _staticdata._tflp
    selfObj._tool_capabilities = _staticdata._tool_capabilities
    selfObj._is_critical_hit = _staticdata._is_critical_hit
    selfObj._faster_arrows_multiplier = _staticdata._faster_arrows_multiplier
    selfObj._add_damage = _staticdata._add_damage
    selfObj._caused_damage = 0
    selfObj._caused_knockback = 0

    local x_bows_registered_arrow_def = self.registered_arrows[selfObj._arrow_name]
    selfObj._arrow_particle_effect = x_bows_registered_arrow_def.custom.particle_effect
    selfObj._arrow_particle_effect_crit = x_bows_registered_arrow_def.custom.particle_effect_crit
    selfObj._arrow_particle_effect_fast = x_bows_registered_arrow_def.custom.particle_effect_fast
    selfObj._flyby_sound_played = {
        ['player_name'] = true
    }

    ---Bow Def
    local x_bows_registered_bow_def = self.registered_bows[selfObj._bow_name]
    selfObj._sound_hit = x_bows_registered_bow_def.custom.sound_hit
    local bow_strength = x_bows_registered_bow_def.custom.strength
    local acc_x_min = x_bows_registered_bow_def.custom.acc_x_min
    local acc_y_min = x_bows_registered_bow_def.custom.acc_y_min
    local acc_z_min = x_bows_registered_bow_def.custom.acc_z_min
    local acc_x_max = x_bows_registered_bow_def.custom.acc_x_max
    local acc_y_max = x_bows_registered_bow_def.custom.acc_y_max
    local acc_z_max = x_bows_registered_bow_def.custom.acc_z_max
    local gravity = x_bows_registered_bow_def.custom.gravity
    local bow_strength_min = x_bows_registered_bow_def.custom.strength_min
    local bow_strength_max = x_bows_registered_bow_def.custom.strength_max

    ---X Enchanting
    selfObj._x_enchanting = _staticdata._x_enchanting or {}

    ---acceleration
    selfObj._player_look_dir = selfObj._user:get_look_dir()

    selfObj._acc_x = selfObj._player_look_dir.x
    selfObj._acc_y = gravity
    selfObj._acc_z = selfObj._player_look_dir.z

    if acc_x_min and acc_x_max then
        selfObj._acc_x = math.random(acc_x_min, acc_x_max)
    end

    if acc_y_min and acc_y_max then
        selfObj._acc_y = math.random(acc_y_min, acc_y_max)
    end

    if acc_z_min and acc_z_max then
        selfObj._acc_z = math.random(acc_z_min, acc_z_max)
    end

    ---strength
    local strength_multiplier = selfObj._tflp

    if strength_multiplier > selfObj._tool_capabilities.full_punch_interval then
        strength_multiplier = 1

        ---faster arrow, only on full punch interval
        if selfObj._faster_arrows_multiplier then
            strength_multiplier = strength_multiplier + (strength_multiplier / selfObj._faster_arrows_multiplier)
        end
    end

    if bow_strength_max and bow_strength_min then
        bow_strength = math.random(bow_strength_min, bow_strength_max)
    end

    selfObj._strength = bow_strength * strength_multiplier

    ---rotation factor
    local x_bows_registered_entity_def = self.registered_entities[selfObj.name]
    selfObj._rotation_factor = x_bows_registered_entity_def._custom.rotation_factor

    if type(selfObj._rotation_factor) == 'function' then
        selfObj._rotation_factor = selfObj._rotation_factor()
    end

    ---add infotext
    selfObj.object:set_properties({
        infotext = selfObj._arrow_name,
    })

    ---idle animation
    if x_bows_registered_entity_def and x_bows_registered_entity_def._custom.animations.idle then
        selfObj.object:set_animation(unpack(x_bows_registered_entity_def._custom.animations.idle)--[[@as table]])
    end

    ---counter, e.g. for initial values set `on_step`
    selfObj._step_count = 0

    ---Callbacks
    local on_after_activate_callback = x_bows_registered_arrow_def.custom.on_after_activate

    if on_after_activate_callback then
        on_after_activate_callback(selfObj)
    end
end

---Function receive a "luaentity" table as `self`. Called when the object dies.
---@param self XBows
---@param selfObj EnityCustomAttrDef
---@param killer ObjectRef|nil
---@return nil
function XBowsEntityDef.on_death(self, selfObj, killer)
    if not selfObj._old_pos then
        selfObj.object:remove()
        return
    end

    -- Infinity enchantment - arrows cannot be retrieved
    if selfObj._x_enchanting.infinity and selfObj._x_enchanting.infinity.value > 0 then
        return
    end

    core.item_drop(ItemStack(selfObj._arrow_name), nil, vector.round(selfObj._old_pos))
end

--- Function receive a "luaentity" table as `self`. Called on every server tick, after movement and collision processing.
---`dtime`: elapsed time since last call. `moveresult`: table with collision info (only available if physical=true).
---@param self XBows
---@param selfObj EnityCustomAttrDef
---@param dtime number
---@return nil
function XBowsEntityDef.on_step(self, selfObj, dtime)
    selfObj._step_count = selfObj._step_count + 1

    if selfObj._step_count == 1 then
        ---initialize
        ---this has to be done here for raycast to kick-in asap
        selfObj.object:set_velocity(vector.multiply(selfObj._player_look_dir, selfObj._strength))
        selfObj.object:set_acceleration({ x = selfObj._acc_x, y = selfObj._acc_y, z = selfObj._acc_z })
        selfObj.object:set_yaw(core.dir_to_yaw(selfObj._player_look_dir))
    end

    local pos = selfObj.object:get_pos()
    selfObj._old_pos = selfObj._old_pos or pos
    local ray = core.raycast(selfObj._old_pos, pos, true, true)
    local pointed_thing = ray:next()

    selfObj._lifetimer = selfObj._lifetimer - dtime
    selfObj._nodechecktimer = selfObj._nodechecktimer - dtime

    -- adjust pitch when flying
    if not selfObj._attached then
        local velocity = selfObj.object:get_velocity()
        local v_rotation = selfObj.object:get_rotation()
        local pitch = math.atan2(velocity.y, math.sqrt(velocity.x ^ 2 + velocity.z ^ 2))

        selfObj.object:set_rotation({
            x = pitch,
            y = v_rotation.y,
            z = v_rotation.z + (selfObj._rotation_factor or math.pi / 2)
        })
    end

    -- remove attached arrows after lifetime
    if selfObj._lifetimer <= 0 then
        selfObj.object:remove()
        return
    end

    -- add particles only when not attached
    if not selfObj._attached and not selfObj._in_liquid then
        selfObj._has_particles = true

        if selfObj._tflp >= selfObj._tool_capabilities.full_punch_interval then
            if selfObj._is_critical_hit then
                self:get_particle_effect_for_arrow(selfObj._arrow_particle_effect_crit, selfObj._old_pos)
            elseif selfObj._faster_arrows_multiplier then
                self:get_particle_effect_for_arrow(selfObj._arrow_particle_effect_fast, selfObj._old_pos)
            else
                self:get_particle_effect_for_arrow(selfObj._arrow_particle_effect, selfObj._old_pos)
            end
        end
    end

    -- remove attached arrows after object dies
    if not selfObj.object:get_attach() and selfObj._attached_to.type == 'object' then
        selfObj.object:remove()
        return
    end

    -- arrow falls down when not attached to node any more
    if selfObj._attached_to.type == 'node' and selfObj._attached and selfObj._nodechecktimer <= 0 then
        local node = core.get_node(selfObj._attached_to.pos)
        selfObj._nodechecktimer = 0.5

        if not node then
            return
        end

        if node.name == 'air' then
            selfObj.object:set_velocity({ x = 0, y = -3, z = 0 })
            selfObj.object:set_acceleration({ x = 0, y = -3, z = 0 })
            -- reset values
            selfObj._attached = false
            selfObj._attached_to.type = ''
            selfObj._attached_to.pos = nil
            selfObj.object:set_properties({ collisionbox = { 0, 0, 0, 0, 0, 0 } })

            return
        end
    end

    while pointed_thing do
        local ip_pos = pointed_thing.intersection_point
        local in_pos = pointed_thing.intersection_normal
        selfObj.pointed_thing = pointed_thing

        if not selfObj._attached then
            for _, object in ipairs(core.get_objects_inside_radius(selfObj.object:get_pos(), 5)) do
                if object:is_player()
                    and object:get_hp() > 0
                    and object:get_player_name() ~= selfObj._user:get_player_name()
                    and not selfObj._flyby_sound_played[object:get_player_name()]
                then
                    selfObj._flyby_sound_played[object:get_player_name()] = true

                    local p1 = selfObj.object:get_pos()
                    local p2 = object:get_pos()
                    local distance = math.round(vector.distance(p1, p2))
                    local gain = 1 / distance

                    core.sound_play({
                        name = 'x_bows_arrow_flyby',
                        gain = gain
                    }, {
                        to_player = object:get_player_name(),
                        pitch = math.random(7, 13) / 10,
                    }, true)
                end
            end
        end

        if pointed_thing.type == 'object'
            and pointed_thing.ref ~= selfObj.object
            and pointed_thing.ref:get_hp() > 0
            and (
                (
                    pointed_thing.ref:is_player()
                    and pointed_thing.ref:get_player_name() ~= selfObj._user:get_player_name()
                )
                or (
                    pointed_thing.ref:get_luaentity()
                    and (
                        pointed_thing.ref:get_luaentity().physical
                        or pointed_thing.ref:get_properties().physical
                    )
                    and pointed_thing.ref:get_luaentity().name ~= '__builtin:item'
                )
            )
            and selfObj.object:get_attach() == nil
            and not selfObj._attached
        then
            if pointed_thing.ref:is_player() then
                core.sound_play('x_bows_arrow_successful_hit', {
                    to_player = selfObj._user:get_player_name(),
                    gain = 0.3
                })
            else
                core.sound_play({
                    name = selfObj._sound_hit,
                    gain = 0.6
                }, {
                    to_player = selfObj._user:get_player_name(),
                    pitch = math.random(7, 13) / 10
                }, true)
            end

            selfObj.object:set_velocity({ x = 0, y = 0, z = 0 })
            selfObj.object:set_acceleration({ x = 0, y = 0, z = 0 })

            -- calculate damage
            local target_armor_groups = pointed_thing.ref:get_armor_groups()
            local _damage = 0

            if selfObj._add_damage then
                -- add damage from quiver
                _damage = _damage + selfObj._add_damage
            end

            if selfObj._x_enchanting.power then
                -- add damage from enchantment
                _damage = _damage + _damage * (selfObj._x_enchanting.power.value / 100)
            end

            for group, base_damage in pairs(selfObj._tool_capabilities.damage_groups) do
                _damage = _damage
                    + base_damage
                    * limit(selfObj._tflp / selfObj._tool_capabilities.full_punch_interval, 0.0, 1.0)
                    * ((target_armor_groups[group] or 0) + get_3d_armor_armor(pointed_thing.ref)) / 100.0
            end

            -- crits
            if selfObj._is_critical_hit then
                _damage = _damage * 2
            end

            -- knockback
            local dir = vector.normalize(vector.subtract(selfObj._shot_from_pos, ip_pos))
            local distance = vector.distance(selfObj._shot_from_pos, ip_pos)
            local knockback = core.calculate_knockback(
                pointed_thing.ref,
                selfObj.object,
                selfObj._tflp,
                {
                    full_punch_interval = selfObj._tool_capabilities.full_punch_interval,
                    damage_groups = { fleshy = _damage },
                },
                dir,
                distance,
                _damage
            )

            if selfObj._x_enchanting.punch then
                -- add knockback from enchantment
                -- the `punch.value` multiplier is too strong so divide it by half
                knockback = knockback * (selfObj._x_enchanting.punch.value / 2)

                pointed_thing.ref:add_velocity({
                    x = dir.x * knockback * -1,
                    y = 7,
                    z = dir.z * knockback * -1
                })
            else
                pointed_thing.ref:add_velocity({
                    x = dir.x * knockback * -1,
                    y = 5,
                    z = dir.z * knockback * -1
                })
            end

            pointed_thing.ref:punch(
                selfObj._user,
                selfObj._tflp,
                {
                    full_punch_interval = selfObj._tool_capabilities.full_punch_interval,
                    damage_groups = { fleshy = _damage, knockback = knockback }
                },
                {
                    x = dir.x * -1,
                    y = -7,
                    z = dir.z * -1
                }
            )

            selfObj._caused_damage = _damage
            selfObj._caused_knockback = knockback

            XBows:show_damage_numbers(selfObj.object:get_pos(), _damage, selfObj._is_critical_hit, selfObj._user)

            -- already dead (entity)
            if not pointed_thing.ref:get_luaentity() and not pointed_thing.ref:is_player() then
                selfObj.object:remove()
                return
            end

            -- already dead (player)
            if pointed_thing.ref:get_hp() <= 0 then
                selfObj.object:remove()
                return
            end

            -- attach arrow prepare
            local rotation = { x = 0, y = 0, z = 0 }

            if in_pos.x == 1 then
                -- x = 0
                -- y = -90
                -- z = 0
                rotation.x = math.random(-10, 10)
                rotation.y = math.random(-100, -80)
                rotation.z = math.random(-10, 10)
            elseif in_pos.x == -1 then
                -- x = 0
                -- y = 90
                -- z = 0
                rotation.x = math.random(-10, 10)
                rotation.y = math.random(80, 100)
                rotation.z = math.random(-10, 10)
            elseif in_pos.y == 1 then
                -- x = -90
                -- y = 0
                -- z = -180
                rotation.x = math.random(-100, -80)
                rotation.y = math.random(-10, 10)
                rotation.z = math.random(-190, -170)
            elseif in_pos.y == -1 then
                -- x = 90
                -- y = 0
                -- z = 180
                rotation.x = math.random(80, 100)
                rotation.y = math.random(-10, 10)
                rotation.z = math.random(170, 190)
            elseif in_pos.z == 1 then
                -- x = 180
                -- y = 0
                -- z = 180
                rotation.x = math.random(170, 190)
                rotation.y = math.random(-10, 10)
                rotation.z = math.random(170, 190)
            elseif in_pos.z == -1 then
                -- x = -180
                -- y = 180
                -- z = -180
                rotation.x = math.random(-190, -170)
                rotation.y = math.random(170, 190)
                rotation.z = math.random(-190, -170)
            end

            if not XBows.settings.x_bows_attach_arrows_to_entities and not pointed_thing.ref:is_player() then
                selfObj.object:remove()
                return
            end

            ---normalize arrow scale when attached to scaled entity
            ---(prevents huge arrows when attached to scaled up entity models)
            local obj_props = selfObj.object:get_properties()
            local obj_to_props = pointed_thing.ref:get_properties()
            local vs = vector.divide(obj_props.visual_size, obj_to_props.visual_size)

            selfObj.object:set_properties({ visual_size = vs })

            -- attach arrow
            local position = vector.subtract(
                ip_pos,
                pointed_thing.ref:get_pos()
            )

            if pointed_thing.ref:is_player() then
                position = vector.multiply(position, 10)
            end

            ---`after` here prevents visual glitch when the arrow still shows as huge for a split second
            ---before the new calculated scale is applied
            core.after(0, function()
                selfObj.object:set_attach(
                    pointed_thing.ref,
                    '',
                    position,
                    rotation,
                    true
                )
            end)

            selfObj._attached = true
            selfObj._attached_to.type = pointed_thing.type
            selfObj._attached_to.pos = position

            -- remove last arrow when too many already attached
            local children = {}
            local projectile_entity = self.registered_arrows[selfObj._arrow_name].custom.projectile_entity

            for _, object in ipairs(pointed_thing.ref:get_children()) do
                if object:get_luaentity() and object:get_luaentity().name == projectile_entity then
                    table.insert(children, object)
                end
            end

            if #children > 5 then
                children[1]:remove()
            end

            if pointed_thing.ref:is_player() then
                local on_hit_player_callback = self.registered_arrows[selfObj._arrow_name].custom.on_hit_player

                if on_hit_player_callback then
                    on_hit_player_callback(selfObj, pointed_thing)
                end
            else
                local on_hit_entity_callback = self.registered_arrows[selfObj._arrow_name].custom.on_hit_entity

                if on_hit_entity_callback then
                    on_hit_entity_callback(selfObj, pointed_thing)
                end
            end

            return

        elseif pointed_thing.type == 'node' and not selfObj._attached then
            local node = core.get_node(pointed_thing.under)
            local node_def = core.registered_nodes[node.name]

            if not node_def then
                return
            end

            selfObj._velocity = selfObj.object:get_velocity()

            if node_def.drawtype == 'liquid' and not selfObj._is_drowning then
                selfObj._is_drowning = true
                selfObj._in_liquid = true
                local drag = 1 / (node_def.liquid_viscosity * 6)
                selfObj.object:set_velocity(vector.multiply(selfObj._velocity, drag))
                selfObj.object:set_acceleration({ x = 0, y = -1.0, z = 0 })

                XBows:get_particle_effect_for_arrow('bubble', selfObj._old_pos)
            elseif selfObj._is_drowning then
                selfObj._is_drowning = false

                if selfObj._velocity then
                    selfObj.object:set_velocity(selfObj._velocity)
                end

                selfObj.object:set_acceleration({ x = 0, y = -9.81, z = 0 })
            end

            if XBows.mesecons and node.name == 'x_bows:target' then
                local distance = vector.distance(pointed_thing.under, ip_pos)
                distance = math.floor(distance * 100) / 100

                -- only close to the center of the target will trigger signal
                if distance < 0.54 then
                    mesecon.receptor_on(pointed_thing.under)
                    core.get_node_timer(pointed_thing.under):start(2)
                end
            end

            if node_def.walkable then
                selfObj.object:set_velocity({ x = 0, y = 0, z = 0 })
                selfObj.object:set_acceleration({ x = 0, y = 0, z = 0 })
                selfObj.object:set_pos(ip_pos)
                selfObj.object:set_rotation(selfObj.object:get_rotation())
                selfObj._attached = true
                selfObj._attached_to.type = pointed_thing.type
                selfObj._attached_to.pos = pointed_thing.under
                selfObj.object:set_properties({ collisionbox = { -0.2, -0.2, -0.2, 0.2, 0.2, 0.2 } })

                -- remove last arrow when too many already attached
                local children = {}
                local projectile_entity = self.registered_arrows[selfObj._arrow_name].custom.projectile_entity

                for _, object in ipairs(core.get_objects_inside_radius(pointed_thing.under, 1)) do
                    if not object:is_player()
                        and object:get_luaentity()
                        and object:get_luaentity().name == projectile_entity
                    then
                        table.insert(children, object)
                    end
                end

                if #children > 5 then
                    children[1]:remove()
                end

                ---Wiggle
                local x_bows_registered_entity_def = self.registered_entities[selfObj.name]
                if x_bows_registered_entity_def and x_bows_registered_entity_def._custom.animations.on_hit_node then
                    selfObj.object:set_animation(
                        unpack(x_bows_registered_entity_def._custom.animations.on_hit_node)--[[@as table]]
                    )
                end

                ---API callbacks
                local on_hit_node_callback = self.registered_arrows[selfObj._arrow_name].custom.on_hit_node

                if on_hit_node_callback then
                    on_hit_node_callback(selfObj, pointed_thing)
                end

                if node_def.on_punch then
                    node_def.on_punch(
                        pointed_thing.under,
                        { name = node.name, param1 = node.param1, param2 = node.param2 },
                        selfObj._user,
                        pointed_thing
                    )
                end

                local new_pos = selfObj.object:get_pos()

                if new_pos then
                    core.add_particlespawner({
                        amount = 5,
                        time = 0.25,
                        minpos = { x = new_pos.x - 0.4, y = new_pos.y + 0.2, z = new_pos.z - 0.4 },
                        maxpos = { x = new_pos.x + 0.4, y = new_pos.y + 0.3, z = new_pos.z + 0.4 },
                        minvel = { x = 0, y = 3, z = 0 },
                        maxvel = { x = 0, y = 4, z = 0 },
                        minacc = { x = 0, y = -28, z = 0 },
                        maxacc = { x = 0, y = -32, z = 0 },
                        minexptime = 1,
                        maxexptime = 1.5,
                        node = { name = node_def.name },
                        collisiondetection = true,
                        object_collision = true,
                    })
                end

                core.sound_play({
                    name = selfObj._sound_hit,
                    gain = 0.6,
                }, {
                    pos = pointed_thing.under,
                    pitch = math.random(7, 13) / 10,
                    max_hear_distance = 16
                }, true)

                return
            end
        end
        pointed_thing = ray:next()
    end

    selfObj._old_pos = pos
end

---Function receive a "luaentity" table as `self`. Called when somebody punches the object.
---Note that you probably want to handle most punches using the automatic armor group system.
---Can return `true` to prevent the default damage mechanism.
---@param self XBows
---@param selfObj EnityCustomAttrDef
---@param puncher ObjectRef|nil
---@param time_from_last_punch number|integer|nil
---@param tool_capabilities ToolCapabilitiesDef
---@param dir Vector
---@param damage number|integer
---@return boolean
function XBowsEntityDef.on_punch(self, selfObj, puncher, time_from_last_punch, tool_capabilities, dir, damage)
    local pos = selfObj.object:get_pos()

    if pos then
        core.sound_play('default_dig_choppy', {
            pos = pos,
            gain = 0.4
        })
    end

    return false
end

---Register new projectile entity
---@param self XBows
---@param name string
---@param def XBowsEntityDef
function XBows.register_entity(self, name, def)
    def._custom = def._custom or {}
    def._custom.animations = def._custom.animations or {}

    local mod_name = def._custom.mod_name or 'x_bows'
    def._custom.name = mod_name .. ':' .. name
    def.initial_properties = mergeTables({
        ---defaults
        visual = 'wielditem',
        collisionbox = { 0, 0, 0, 0, 0, 0 },
        selectionbox = { 0, 0, 0, 0, 0, 0 },
        physical = false,
        textures = { 'air' },
        hp_max = 1,
        visual_size = { x = 1, y = 1, z = 1 },
        glow = 1
    }, def.initial_properties or {})

    def.on_death = function(selfObj, killer)
        return XBowsEntityDef:on_death(selfObj, killer)
    end

    if def._custom.on_death then
        def.on_death = def._custom.on_death
    end

    def.on_activate = function(selfObj, killer)
        return XBowsEntityDef:on_activate(selfObj, killer)
    end

    def.on_step = function(selfObj, dtime)
        return XBowsEntityDef:on_step(selfObj, dtime)
    end

    def.on_punch = function(selfObj, puncher, time_from_last_punch, tool_capabilities, dir, damage)
        return XBowsEntityDef:on_punch(selfObj, puncher, time_from_last_punch, tool_capabilities, dir, damage)
    end

    if def._custom.on_punch then
        def.on_punch = def._custom.on_punch
    end

    self.registered_entities[def._custom.name] = def

    core.register_entity(def._custom.name, {
        initial_properties = def.initial_properties,
        on_death = def.on_death,
        on_activate = def.on_activate,
        on_step = def.on_step,
        on_punch = def.on_punch
    })
end

----
--- QUIVER API
----

---Ensures a quiver stack has a unique quiver_id, generating one if missing.
---@param self XBowsQuiver
---@param stack ItemStack
---@return string The quiver_id
function XBowsQuiver.get_or_init_quiver_id(self, stack)
    if not stack or stack:is_empty() then
        return ''
    end

    local meta = stack:get_meta()
    local qid = meta:get_string('quiver_id')

    if qid == '' then
        qid = stack:get_name() .. '_' .. XBows.uuid()
        meta:set_string('quiver_id', qid)
    end

    return qid
end

---Initializes a quiver in an inventory slot, ensuring it has an ID, creating its detached inventory and setting visual state.
---@param self XBowsQuiver
---@param player ObjectRef
---@param inventory InvRef
---@param listname string
---@param index? number
function XBowsQuiver.init_quiver_in_slot(self, player, inventory, listname, index)
    index = index or 1
    local stack = inventory:get_stack(listname, index)
    if not stack or stack:is_empty() then
        return
    end

    if stack:get_name() == 'x_bows:quiver_open' then
        stack = self:get_replacement_item(stack, 'x_bows:quiver')
    end

    local quiver_id = self:get_or_init_quiver_id(stack)
    inventory:set_stack(listname, index, stack)

    local st_meta = stack:get_meta()
    local detached_inv = self:get_or_create_detached_inv(
        quiver_id,
        player:get_player_name(),
        st_meta:get_string('quiver_items')
    )

    if detached_inv then
        if detached_inv:is_empty('main') then
            XBowsQuiver.quiver_empty_state[player:get_player_name()] = false
            self:show_3d_quiver(player, { is_empty = true })
        else
            XBowsQuiver.quiver_empty_state[player:get_player_name()] = true
            self:show_3d_quiver(player)
        end
    end
end

---Close one or all open quivers in players inventory
---@param self XBowsQuiver
---@param player ObjectRef
---@param quiver_id? string If `nil` then all open quivers will be closed
---@return nil
function XBowsQuiver.close_quiver(self, player, quiver_id)
    local player_inv = player:get_inventory()
    if not player_inv then
        return
    end

    -- Normalize x_bows:quiver_inv if it holds an open quiver
    local q_st = player_inv:get_stack('x_bows:quiver_inv', 1)
    if not q_st:is_empty() and q_st:get_name() == 'x_bows:quiver_open' then
        if not quiver_id or q_st:get_meta():get_string('quiver_id') == quiver_id then
            local replace_item = self:get_replacement_item(q_st, 'x_bows:quiver')
            player_inv:set_stack('x_bows:quiver_inv', 1, replace_item)
        end
    end

    ---find matching quiver item in players main inventory
    if player_inv:contains_item('main', 'x_bows:quiver_open') then
        local inv_list = player_inv:get_list('main')

        for i, st in ipairs(inv_list) do
            local st_meta = st:get_meta()

            if not st:is_empty() and st:get_name() == 'x_bows:quiver_open' then
                if not quiver_id or st_meta:get_string('quiver_id') == quiver_id then
                    local replace_item = self:get_replacement_item(st, 'x_bows:quiver')
                    player_inv:set_stack('main', i, replace_item)
                    if quiver_id then
                        break
                    end
                end
            end
        end
    end
end

---Swap item in player inventory indicating open quiver. Preserve all ItemStack definition and meta.
---@param self XBowsQuiver
---@param from_stack ItemStack transfer data from this item
---@param to_item_name string transfer data to this item
---@return ItemStack ItemStack replacement item
function XBowsQuiver.get_replacement_item(self, from_stack, to_item_name)
    local replace_item = ItemStack(from_stack)
    replace_item:set_name(to_item_name)
    return replace_item
end

---Gets arrow from quiver
---@param self XBowsQuiver
---@param player ObjectRef
---@diagnostic disable-next-line: codestyle-check
---@return {["found_arrow_stack"]: ItemStack|nil, ["quiver_id"]: string|nil, ["quiver_name"]: string|nil, ["found_arrow_stack_idx"]: number}
function XBowsQuiver.get_itemstack_arrow_from_quiver(self, player)
    local player_inv = player:get_inventory()
    local wielded_stack = player:get_wielded_item()
    ---@type ItemStack|nil
    local found_arrow_stack = nil
    local found_arrow_stack_idx = 1
    local prev_detached_inv_list = {}
    local quiver_id = nil
    local quiver_name = nil

    ---check quiver inventory slot
    if player_inv and player_inv:contains_item('x_bows:quiver_inv', 'x_bows:quiver') then
        local player_name = player:get_player_name()
        local quiver_stack = player_inv:get_stack('x_bows:quiver_inv', 1)
        quiver_id = self:get_or_init_quiver_id(quiver_stack)
        player_inv:set_stack('x_bows:quiver_inv', 1, quiver_stack)

        local st_meta = quiver_stack:get_meta()
        local detached_inv = self:get_or_create_detached_inv(
            quiver_id,
            player_name,
            st_meta:get_string('quiver_items')
        )

        if detached_inv and not detached_inv:is_empty('main') then
            local detached_inv_list = detached_inv:get_list('main')
            prev_detached_inv_list = detached_inv_list

            ---find arrows inside quiver inventory
            for j, qst in ipairs(detached_inv_list) do
                if not qst:is_empty() and not found_arrow_stack then
                    local is_allowed_ammunition = self:is_allowed_ammunition(wielded_stack:get_name(), qst:get_name())

                    if is_allowed_ammunition then
                        quiver_name = quiver_stack:get_name()
                        found_arrow_stack = ItemStack({ name = qst:get_name(), count = 1 })
                        found_arrow_stack_idx = j
                        break
                    end
                end
            end
        end

        if found_arrow_stack then
            ---show HUD - quiver inventory
            self:udate_or_create_hud(player, prev_detached_inv_list, found_arrow_stack_idx)
        end
    end

    if not found_arrow_stack and self.fallback_quiver then
        ---find matching quiver item in players inventory
        if player_inv and player_inv:contains_item('main', 'x_bows:quiver') then
            local inv_list = player_inv:get_list('main')

            for i, st in ipairs(inv_list) do
                if not st:is_empty() and st:get_name() == 'x_bows:quiver' then
                    local player_name = player:get_player_name()
                    quiver_id = self:get_or_init_quiver_id(st)
                    player_inv:set_stack('main', i, st)

                    local st_meta = st:get_meta()
                    local detached_inv = self:get_or_create_detached_inv(
                        quiver_id,
                        player_name,
                        st_meta:get_string('quiver_items')
                    )

                    if detached_inv and not detached_inv:is_empty('main') then
                        local detached_inv_list = detached_inv:get_list('main')
                        prev_detached_inv_list = detached_inv_list

                        ---find arrows inside quiver inventory
                        for j, qst in ipairs(detached_inv_list) do
                            if not qst:is_empty() and not found_arrow_stack then
                                local is_allowed_ammunition = self:is_allowed_ammunition(
                                    wielded_stack:get_name(),
                                    qst:get_name()
                                )

                                if is_allowed_ammunition then
                                    quiver_name = st:get_name()
                                    found_arrow_stack = ItemStack({ name = qst:get_name(), count = 1 })
                                    found_arrow_stack_idx = j
                                    break
                                end
                            end
                        end
                    end
                end

                if found_arrow_stack then
                    ---show HUD - quiver inventory
                    self:udate_or_create_hud(player, prev_detached_inv_list, found_arrow_stack_idx)
                    break
                end
            end
        end
    end

    return {
        found_arrow_stack = found_arrow_stack,
        quiver_id = quiver_id,
        quiver_name = quiver_name,
        found_arrow_stack_idx = found_arrow_stack_idx
    }
end

---Remove all added HUDs
---@param self XBowsQuiver
---@param player ObjectRef
---@return nil
function XBowsQuiver.remove_hud(self, player)
    local player_name = player:get_player_name()

    if self.hud_item_ids[player_name] then
        for _, v in pairs(self.hud_item_ids[player_name]) do
            if type(v) == 'table' then
                for _, v2 in pairs(v) do
                    player:hud_remove(v2)
                end
            else
                player:hud_remove(v)
            end
        end

        self.hud_item_ids[player_name] = {
            arrow_inv_img = {},
            stack_count = {}
        }
    else
        self.hud_item_ids[player_name] = {
            arrow_inv_img = {},
            stack_count = {}
        }
    end
end

---@todo implement hud_change?
---Update or create quiver HUD
---@param self XBowsQuiver
---@param player ObjectRef
---@param inv_list ItemStack[]
---@param idx? number
---@return nil
function XBowsQuiver.udate_or_create_hud(self, player, inv_list, idx)
    local player_meta = player:get_meta()
    local x_bows_show_hud_overlay = player_meta:get_string('x_bows_show_hud_overlay')

    if x_bows_show_hud_overlay == 'false' then
        return
    end

    local _idx = idx or 1
    local player_name = player:get_player_name()
    local selected_bg_added = false
    local is_arrow = #inv_list == 1
    local item_def = core.registered_items['x_bows:quiver']
    local is_no_ammo = false

    if is_arrow then
        item_def = core.registered_items[inv_list[1]:get_name()]
        is_no_ammo = inv_list[1]:get_name() == 'x_bows:no_ammo'
    end

    if is_no_ammo then
        item_def = {
            inventory_image = 'x_bows_arrow_slot.png',
            short_description = S('No Ammo') .. '!'
        }
    end

    if not item_def then
        return
    end

    ---cancel previous timeouts and reset
    if self.after_job[player_name] then
        for _, v in pairs(self.after_job[player_name]) do
            v:cancel()
        end

        self.after_job[player_name] = {}
    else
        self.after_job[player_name] = {}
    end

    self:remove_hud(player)

    ---title image
    self.hud_item_ids[player_name].title_image = player:hud_add({
        type = 'image',
        position = { x = 1, y = 0.5 },
        offset = { x = -120, y = -140 },
        text = item_def.inventory_image,
        scale = { x = 4, y = 4 },
        alignment = 0,
    })

    ---title copy
    self.hud_item_ids[player_name].title_copy = player:hud_add({
        type = 'text',
        position = { x = 1, y = 0.5 },
        offset = { x = -120, y = -75 },
        text = item_def.short_description,
        alignment = 0,
        scale = { x = 100, y = 30 },
        number = 0xFFFFFF,
    })

    ---hotbar bg
    self.hud_item_ids[player_name].hotbar_bg = player:hud_add({
        type = 'image',
        position = { x = 1, y = 0.5 },
        offset = { x = -238, y = 0 },
        text = is_arrow and 'x_bows_single_hotbar.png' or 'x_bows_quiver_hotbar.png',
        scale = { x = 1, y = 1 },
        alignment = { x = 1, y = 0 },
    })

    for j, qst in ipairs(inv_list) do
        if not qst:is_empty() then
            local found_arrow_stack_def = core.registered_items[qst:get_name()]

            if is_no_ammo then
                found_arrow_stack_def = item_def
            end

            if not selected_bg_added and j == _idx then
                selected_bg_added = true

                ---ui selected bg
                self.hud_item_ids[player_name].hotbar_selected = player:hud_add({
                    type = 'image',
                    position = { x = 1, y = 0.5 },
                    offset = { x = -308 + (j * 74), y = 2 },
                    text = 'x_bows_hotbar_selected.png',
                    scale = { x = 1, y = 1 },
                    alignment = { x = 1, y = 0 },
                })
            end

            if found_arrow_stack_def then
                ---arrow inventory image
                table.insert(self.hud_item_ids[player_name].arrow_inv_img, player:hud_add({
                    type = 'image',
                    position = { x = 1, y = 0.5 },
                    offset = { x = -300 + (j * 74), y = 0 },
                    text = found_arrow_stack_def.inventory_image,
                    scale = { x = 4, y = 4 },
                    alignment = { x = 1, y = 0 },
                }))

                ---stack count
                table.insert(self.hud_item_ids[player_name].stack_count, player:hud_add({
                    type = 'text',
                    position = { x = 1, y = 0.5 },
                    offset = { x = -244 + (j * 74), y = 23 },
                    text = is_no_ammo and 0 or qst:get_count(),
                    alignment = -1,
                    scale = { x = 50, y = 10 },
                    number = 0xFFFFFF,
                }))
            end
        end
    end

    ---@param v_player_name string
    table.insert(self.after_job[player_name], core.after(10, function(v_player_name)
        local v_player = core.get_player_by_name(v_player_name)
        if v_player and v_player:is_valid() then
            self:remove_hud(v_player)
        end
    end, player_name))
end

---Alias for typo in method name
XBowsQuiver.update_or_create_hud = XBowsQuiver.udate_or_create_hud

---Alias for backwards compatibility and cross-object safety
XBows.get_or_create_detached_inv = function(self, ...)
    return XBowsQuiver:get_or_create_detached_inv(...)
end

---Get existing detached inventory or create new one
---@param self XBowsQuiver
---@param quiver_id string
---@param player_name string
---@param quiver_items? string
---@return InvRef|nil
function XBowsQuiver.get_or_create_detached_inv(self, quiver_id, player_name, quiver_items)
    if not quiver_id or quiver_id == '' then
        return nil
    end

    local detached_inv = core.get_inventory({ type = 'detached', name = quiver_id })

    if not detached_inv then
        detached_inv = core.create_detached_inventory(quiver_id, {
            ---@param inv InvRef detached inventory
            ---@param from_list string
            ---@param from_index number
            ---@param to_list string
            ---@param to_index number
            ---@param count number
            ---@param player ObjectRef
            allow_move = function(inv, from_list, from_index, to_list, to_index, count, player)
                if self:quiver_can_allow(inv, player) then
                    return count
                else
                    return 0
                end
            end,
            ---@param inv InvRef detached inventory
            ---@param listname string listname of the inventory, e.g. `'main'`
            ---@param index number
            ---@param stack ItemStack
            ---@param player ObjectRef
            allow_put = function(inv, listname, index, stack, player)
                if core.get_item_group(stack:get_name(), 'arrow') ~= 0 and self:quiver_can_allow(inv, player) then
                    return stack:get_count()
                else
                    return 0
                end
            end,
            ---@param inv InvRef detached inventory
            ---@param listname string listname of the inventory, e.g. `'main'`
            ---@param index number
            ---@param stack ItemStack
            ---@param player ObjectRef
            allow_take = function(inv, listname, index, stack, player)
                if self:quiver_can_allow(inv, player) then
                    return stack:get_count()
                else
                    return 0
                end
            end,
            ---@param inv InvRef detached inventory
            ---@param from_list string
            ---@param from_index number
            ---@param to_list string
            ---@param to_index number
            ---@param count number
            ---@param player ObjectRef
            on_move = function(inv, from_list, from_index, to_list, to_index, count, player)
                self:save(inv, player)
            end,
            ---@param inv InvRef detached inventory
            ---@param listname string listname of the inventory, e.g. `'main'`
            ---@param index number index where was item put
            ---@param stack ItemStack stack of item what was put
            ---@param player ObjectRef
            on_put = function(inv, listname, index, stack, player)
                local quiver_inv_st = player:get_inventory():get_stack('x_bows:quiver_inv', 1)

                if quiver_inv_st and quiver_inv_st:get_meta():get_string('quiver_id') == inv:get_location().name then
                    if inv:is_empty('main') then
                        self:show_3d_quiver(player, { is_empty = true })
                    else
                        self:show_3d_quiver(player)
                    end
                end

                self:save(inv, player)
            end,
            ---@param inv InvRef detached inventory
            ---@param listname string listname of the inventory, e.g. `'main'`
            ---@param index number
            ---@param stack ItemStack
            ---@param player ObjectRef
            on_take = function(inv, listname, index, stack, player)
                local quiver_inv_st = player:get_inventory():get_stack('x_bows:quiver_inv', 1)

                if quiver_inv_st and quiver_inv_st:get_meta():get_string('quiver_id') == inv:get_location().name then
                    if inv:is_empty('main') then
                        self:show_3d_quiver(player, { is_empty = true })
                    else
                        self:show_3d_quiver(player)
                    end
                end

                self:save(inv, player)
            end,
        }, player_name)

        detached_inv:set_size('main', 3 * 1)

        ---populate items in inventory only upon creation
        if quiver_items and quiver_items ~= '' then
            self:set_string_to_inv(detached_inv, quiver_items)
        end
    end

    return detached_inv
end

---Get formspec for quiver
---@param self XBowsQuiver
---@param name string
---@return string Formspec
function XBowsQuiver.get_formspec(self, name)
    -- Fetch inventory to check which slots currently have arrows
    local inv = core.get_inventory({ type = 'detached', name = name })
    local invlist = inv and inv:get_list('main')

    local formspec = {
        'formspec_version[6]',
        'size[10.75,7.4]',
        'box[0,0;10.75,7.4;#101010]',
        'spacing[0.25,0.25]',

        -- 1. Sleek dark mode theme for inventory slots and hover states
        'listcolors[#1a1a1a;#2c2c2c;#333333;#0d0d0d;#ffffff]',

        -- 2. Quiver container (3 slots, centered horizontally)
        'container[3.625,0.5]',
    }

    --- Placeholder arrow icons for empty quiver slots (relative to container, placed before list)
    for i = 1, 3 do
        if not invlist or not invlist[i] or invlist[i]:is_empty() then
            local px = (i - 1) * 1.25
            formspec[#formspec + 1] = 'image[' .. px .. ',0;1,1;x_bows_arrow_slot.png]'
        end
    end

    --- Quiver detached inventory (3 slots)
    formspec[#formspec + 1] = 'list[detached:' .. name .. ';main;0,0;3,1;]'
    formspec[#formspec + 1] = 'container_end[]'

    -- 3. Full player inventory container (8 columns x 4 rows)
    formspec[#formspec + 1] = 'container[0.5,1.9]'

    --- Main storage inventory (24 slots: rows 2-4, slots 9 to 32)
    formspec[#formspec + 1] = 'list[current_player;main;0,0;8,3;8]'

    --- Sleek accent divider line between main storage and hotbar
    formspec[#formspec + 1] = 'box[0,3.65;9.75,0.02;#282828]'

    --- Active Hotbar (8 slots: row 1, slots 1 to 8)
    formspec[#formspec + 1] = 'list[current_player;main;0,3.85;8,1;0]'
    formspec[#formspec + 1] = 'container_end[]'

    -- 4. Shift-click rings between quiver and player inventory
    formspec[#formspec + 1] = 'listring[detached:' .. name .. ';main]'
    formspec[#formspec + 1] = 'listring[current_player;main]'

    return table.concat(formspec, '')
end

---Convert inventory of itemstacks to serialized string
---@param self XBowsQuiver
---@param inv InvRef
---@return {['inv_string']: string, ['content_description']: string}
function XBowsQuiver.get_string_from_inv(self, inv)
    local inv_list = inv:get_list('main')
    local t = {}
    local content_description = ''

    for i, st in ipairs(inv_list) do
        if not st:is_empty() then
            table.insert(t, st:to_table())
            content_description = content_description .. '\n' .. st:get_short_description() .. ' ' .. st:get_count()
        else
            table.insert(t, { is_empty = true })
        end
    end

    return {
        inv_string = core.serialize(t),
        content_description = content_description == '' and '\n' .. S('Empty') or content_description
    }
end

---Set items from serialized string to inventory
---@param self XBowsQuiver
---@param inv InvRef inventory to add items to
---@param str string previously stringified inventory of itemstacks
---@return nil
function XBowsQuiver.set_string_to_inv(self, inv, str)
    local t = (str and str ~= '') and core.deserialize(str) or nil
    local size = inv:get_size('main')

    for i = 1, size do
        local item = t and t[i]
        if item and not item.is_empty then
            inv:set_stack('main', i, ItemStack(item))
        else
            inv:set_stack('main', i, ItemStack(nil))
        end
    end
end

---Save quiver inventory to itemstack meta
---@param self XBowsQuiver
---@param inv InvRef
---@param player ObjectRef
---@param quiver_is_closed? boolean
---@return boolean True if quiver was found in player inventory and saved
function XBowsQuiver.save(self, inv, player, quiver_is_closed)
    local player_inv = player:get_inventory() --[[@as InvRef]]
    if not player_inv then
        return false
    end

    local inv_loc = inv:get_location()
    local player_quiver_inv_stack = player_inv:get_stack('x_bows:quiver_inv', 1)

    if not player_quiver_inv_stack:is_empty()
        and player_quiver_inv_stack:get_meta():get_string('quiver_id') == inv_loc.name
    then
        local st_meta = player_quiver_inv_stack:get_meta()
        ---save inventory items in quiver item meta
        local string_from_inventory_result = self:get_string_from_inv(inv)

        st_meta:set_string('quiver_items', string_from_inventory_result.inv_string)

        ---update description while preserving base stats (faster arrows, bonus damage)
        local qdef = self.registered_quivers[player_quiver_inv_stack:get_name()]
        local base_desc = (qdef and qdef.short_description) or player_quiver_inv_stack:get_short_description()
        local new_description = base_desc .. '\n' .. string_from_inventory_result.content_description .. '\n'

        st_meta:set_string('description', new_description)
        player_inv:set_stack('x_bows:quiver_inv', 1, player_quiver_inv_stack)
        return true
    elseif player_inv then
        ---find matching quiver item in players inventory
        local inv_list = player_inv:get_list('main')

        for i, st in ipairs(inv_list) do
            local st_name = st:get_name()
            local st_meta = st:get_meta()

            if not st:is_empty()
                and (st_name == 'x_bows:quiver' or st_name == 'x_bows:quiver_open')
                and st_meta:get_string('quiver_id') == inv_loc.name
            then
                ---save inventory items in quiver item meta
                local string_from_inventory_result = self:get_string_from_inv(inv)

                st_meta:set_string('quiver_items', string_from_inventory_result.inv_string)

                ---update description while preserving base stats (faster arrows, bonus damage)
                local qdef = self.registered_quivers[st_name]
                local base_desc = (qdef and qdef.short_description) or st:get_short_description()
                local new_description = base_desc .. '\n' .. string_from_inventory_result.content_description .. '\n'

                st_meta:set_string('description', new_description)
                player_inv:set_stack('main', i, st)

                return true
            end
        end
    end

    return false
end

---Check if we are allowing actions in the correct quiver inventory
---@param self XBowsQuiver
---@param inv InvRef
---@param player ObjectRef
---@return boolean
function XBowsQuiver.quiver_can_allow(self, inv, player)
    local player_inv = player:get_inventory() --[[@as InvRef]]
    local inv_loc = inv:get_location()
    local player_quiver_inv_stack = player_inv:get_stack('x_bows:quiver_inv', 1)

    if not player_quiver_inv_stack:is_empty()
        and player_quiver_inv_stack:get_meta():get_string('quiver_id') == inv_loc.name
    then
        ---find quiver in player `quiver_inv` inv list
        return true
    elseif player_inv then
        ---find quiver in player `main` inv list
        local inv_list = player_inv:get_list('main')

        for i, st in ipairs(inv_list) do
            local st_name = st:get_name()
            local st_meta = st:get_meta()

            if not st:is_empty()
                and (st_name == 'x_bows:quiver' or st_name == 'x_bows:quiver_open')
                and st_meta:get_string('quiver_id') == inv_loc.name
            then
                return true
            end
        end
    end

    return false
end

---Open quiver
---@param self XBows
---@param itemstack ItemStack
---@param user ObjectRef
---@return ItemStack
function XBows.open_quiver(self, itemstack, user)
    local pname = user:get_player_name()
    local quiver_id = XBowsQuiver:get_or_init_quiver_id(itemstack)
    local itemstack_meta = itemstack:get_meta()
    local quiver_items = itemstack_meta:get_string('quiver_items')

    XBowsQuiver:get_or_create_detached_inv(quiver_id, pname, quiver_items)

    ---show open variation of quiver
    local replace_item = XBowsQuiver:get_replacement_item(itemstack, 'x_bows:quiver_open')

    itemstack:replace(replace_item)

    core.sound_play('x_bows_quiver', {
        to_player = user:get_player_name(),
        gain = 0.1
    })

    core.show_formspec(pname, quiver_id, XBowsQuiver:get_formspec(quiver_id))
    return itemstack
end

---Register sfinv page
---@param self XBowsQuiver
function XBowsQuiver.sfinv_register_page(self)
    sfinv.register_page('x_bows:quiver_page', {
        title = 'X Bows',
        get = function(this, player, context)
            local formspec = {
                ---arrow
                'label[0,0;' .. core.formspec_escape(S('Arrows')) .. ':]',
                'image[0,0.5;1,1;x_bows_arrow_slot.png]',
                'list[current_player;x_bows:arrow_inv;0,0.5;1,1;]',
                ---quiver
                'label[3.5,0;' .. core.formspec_escape(S('Quiver')) .. ':]',
                'image[3.5,0.5;1,1;x_bows_quiver_slot.png]',
                'list[current_player;x_bows:quiver_inv;3.5,0.5;1,1;]',
                ---settings button
                'image_button[7,3.5;1,1;x_bows_settings_btn.png;x_bows_settings_btn;]',
                'tooltip[x_bows_settings_btn;' .. core.formspec_escape(S('X Bows Settings')) .. ']'
            }

            local player_inv = player:get_inventory() --[[@as InvRef]]
            context._itemstack_arrow = player_inv:get_stack('x_bows:arrow_inv', 1)
            context._itemstack_quiver = player_inv:get_stack('x_bows:quiver_inv', 1)

            if context._itemstack_arrow and not context._itemstack_arrow:is_empty() then
                local x_bows_registered_arrow_def = self.registered_arrows[context._itemstack_arrow:get_name()]
                local short_description = context._itemstack_arrow:get_short_description()

                if x_bows_registered_arrow_def and short_description then
                    formspec[#formspec + 1] = 'label[0,1.5;' ..
                        core.formspec_escape(short_description) .. '\n' ..
                        core.formspec_escape(x_bows_registered_arrow_def.custom.description_abilities) .. ']'
                end
            end

            if context._itemstack_quiver and not context._itemstack_quiver:is_empty() then
                local quiver_id = self:get_or_init_quiver_id(context._itemstack_quiver)
                player_inv:set_stack('x_bows:quiver_inv', 1, context._itemstack_quiver)

                local st_meta = context._itemstack_quiver:get_meta()
                self:get_or_create_detached_inv(quiver_id, player:get_player_name(), st_meta:get_string('quiver_items'))

                local short_description = context._itemstack_quiver:get_short_description()

                ---description
                if short_description then
                    formspec[#formspec + 1] = 'label[3.5,1.5;' ..
                        core.formspec_escape(short_description) .. ']'
                end

                formspec[#formspec + 1] = 'list[detached:' .. quiver_id .. ';main;4.5,0.5;3,1;]'
                formspec[#formspec + 1] = 'listring[detached:' .. quiver_id .. ';main]'
                formspec[#formspec + 1] = 'listring[current_player;main]'
            else
                formspec[#formspec + 1] = 'listring[current_player;x_bows:quiver_inv]'
                formspec[#formspec + 1] = 'listring[current_player;main]'
            end

            return sfinv.make_formspec(player, context, table.concat(formspec, ''), true)
        end
    })
end

function XBowsQuiver.show_settings_page(self, player)
    local player_meta = player:get_meta()
    local x_bows_show_damage_numbers_player = player_meta:get_string('x_bows_show_damage_numbers')
    local x_bows_show_damage_numbers_settings = XBows.settings.x_bows_show_damage_numbers
    local x_bows_show_damage_numbers_priv = core.check_player_privs(player, 'x_bows_show_damage_numbers')
    local x_bows_show_hud_overlay = player_meta:get_string('x_bows_show_hud_overlay')
    x_bows_show_damage_numbers_player = x_bows_show_damage_numbers_player == 'true' and 'true' or 'false'
    x_bows_show_hud_overlay = x_bows_show_hud_overlay == 'true' and 'true' or 'false'
    local line_height_default = 0.5
    local line_height = line_height_default

    local formspec = {
        'size[11,5.5,false]',
        'label[0.5,0.5;', S('X Bows Settings'), ']',
        'button_exit[4.5,5;2,0.5;x_bows_settings_done_btn;', S('Done'), ']',
    }

    -- Show damage numbers
    line_height = line_height * 2
    formspec[#formspec + 1] = 'checkbox[0.5,' .. line_height .. ';x_bows_show_damage_numbers;' .. S('Show Damage Numbers') .. ';' .. x_bows_show_damage_numbers_player .. ']'
    formspec[#formspec + 1] = 'tooltip[x_bows_show_damage_numbers;' .. S('Shows the amount of damage done to the mob or player with the arrow.') .. ']'

    if not x_bows_show_damage_numbers_settings and not x_bows_show_damage_numbers_priv then
        -- Server setting disabled but player setting enabled
        line_height = line_height + line_height_default
        formspec[#formspec + 1] = 'label[0.5, ' .. line_height .. ';' .. S('Disabled by server. This will have no effect without "x_bows_show_damage_numbers" privilege.') .. ']'
    end

    -- Display HUD
    line_height = line_height + line_height_default
    formspec[#formspec + 1] = 'checkbox[0.5,' .. line_height .. ';x_bows_show_hud_overlay;' .. S('Show HUD Overlay') .. ';' .. x_bows_show_hud_overlay .. ']'
    formspec[#formspec + 1] = 'tooltip[x_bows_show_hud_overlay;' .. S('Displays the HUD overlay on the right side of the screen, showing the current arrows, the selected arrow, and their total number.') .. ']'

    formspec = table.concat(formspec, '')

    core.show_formspec(player:get_player_name(), 'xbows_settings_page', formspec)
end

---Register i3 page
function XBowsQuiver.i3_register_page(self)
    i3.new_tab('x_bows_quiver_page', {
        description = 'X Bows',
        slots = true,
        formspec = function(player, data, fs)
            local formspec = {
                ---arrow
                'label[0.5,1;' .. core.formspec_escape(S('Arrows')) .. ':]',
                'list[current_player;x_bows:arrow_inv;0.5,1.5;1,1;]',
                ---quiver
                'label[5,1;' .. core.formspec_escape(S('Quiver')) .. ':]',
                'list[current_player;x_bows:quiver_inv;5,1.5;1,1;]',
                ---settings button
                'image_button[8.5,5.5;1,1;x_bows_settings_btn.png;x_bows_settings_btn;]',
                'tooltip[x_bows_settings_btn;' .. core.formspec_escape(S('X Bows Settings')) .. ']'
            }

            local context = {}
            local player_inv = player:get_inventory()
            context._itemstack_arrow = player_inv:get_stack('x_bows:arrow_inv', 1)
            context._itemstack_quiver = player_inv:get_stack('x_bows:quiver_inv', 1)

            if context._itemstack_arrow and not context._itemstack_arrow:is_empty() then
                local x_bows_registered_arrow_def = self.registered_arrows[context._itemstack_arrow:get_name()]

                if x_bows_registered_arrow_def then
                    formspec[#formspec + 1] = 'label[0.5,3;' ..
                        core.formspec_escape(context._itemstack_arrow:get_short_description()) .. '\n' ..
                        core.formspec_escape(x_bows_registered_arrow_def.custom.description_abilities) .. ']'
                end
            end

            if context._itemstack_quiver and not context._itemstack_quiver:is_empty() then
                local quiver_id = self:get_or_init_quiver_id(context._itemstack_quiver)
                player_inv:set_stack('x_bows:quiver_inv', 1, context._itemstack_quiver)

                local st_meta = context._itemstack_quiver:get_meta()
                self:get_or_create_detached_inv(quiver_id, player:get_player_name(), st_meta:get_string('quiver_items'))

                ---description
                formspec[#formspec + 1] = 'label[5,3;' ..
                    core.formspec_escape(context._itemstack_quiver:get_short_description()) .. ']'
                formspec[#formspec + 1] = 'list[detached:' .. quiver_id .. ';main;6.3,1.5;3,1;]'
                formspec[#formspec + 1] = 'listring[detached:' .. quiver_id .. ';main]'
                formspec[#formspec + 1] = 'listring[current_player;main]'
            else
                formspec[#formspec + 1] = 'listring[current_player;x_bows:quiver_inv]'
                formspec[#formspec + 1] = 'listring[current_player;main]'
            end

            formspec = table.concat(formspec, '')

            fs(formspec)
        end
    })
end

---Register i3 page
function XBowsQuiver.ui_register_page(self)
    unified_inventory.register_page('x_bows:quiver_page', {
        get_formspec = function(player, data, fs)
            local formspec = {
                unified_inventory.style_full.standard_inv_bg,
                'listcolors[#00000000;#00000000]',
                ---arrow
                'label[0.5,0.5;' .. core.formspec_escape(S('Arrows')) .. ':]',
                unified_inventory.single_slot(0.4, 0.9),
                'list[current_player;x_bows:arrow_inv;0.5,1;1,1;]',
                ---quiver
                'label[5,0.5;' .. core.formspec_escape(S('Quiver')) .. ':]',
                unified_inventory.single_slot(4.9, 0.9),
                'list[current_player;x_bows:quiver_inv;5,1;1,1;]',
                ---settings button
                'image_button[9,4.5;1,1;x_bows_settings_btn.png;x_bows_settings_btn;]',
                'tooltip[x_bows_settings_btn;' .. core.formspec_escape(S('X Bows Settings')) .. ']'
            }

            local context = {}
            context._itemstack_arrow = player:get_inventory():get_stack('x_bows:arrow_inv', 1)
            context._itemstack_quiver = player:get_inventory():get_stack('x_bows:quiver_inv', 1)

            if context._itemstack_arrow and not context._itemstack_arrow:is_empty() then
                local x_bows_registered_arrow_def = self.registered_arrows[context._itemstack_arrow:get_name()]

                if x_bows_registered_arrow_def then
                    formspec[#formspec + 1] = 'label[0.5,2.5;' ..
                        core.formspec_escape(context._itemstack_arrow:get_short_description()) .. '\n' ..
                        core.formspec_escape(x_bows_registered_arrow_def.custom.description_abilities) .. ']'
                end
            end


            if context._itemstack_quiver and not context._itemstack_quiver:is_empty() then
                local quiver_id = self:get_or_init_quiver_id(context._itemstack_quiver)
                local player_inv = player:get_inventory()
                player_inv:set_stack('x_bows:quiver_inv', 1, context._itemstack_quiver)

                local st_meta = context._itemstack_quiver:get_meta()
                self:get_or_create_detached_inv(quiver_id, player:get_player_name(), st_meta:get_string('quiver_items'))

                ---description
                formspec[#formspec + 1] = 'label[5,2.5;' ..
                    core.formspec_escape(context._itemstack_quiver:get_short_description()) .. ']'
                formspec[#formspec + 1] = unified_inventory.single_slot(6.4, 0.9)
                formspec[#formspec + 1] = unified_inventory.single_slot(7.65, 0.9)
                formspec[#formspec + 1] = unified_inventory.single_slot(8.9, 0.9)
                formspec[#formspec + 1] = 'list[detached:' .. quiver_id .. ';main;6.5,1;3,1;]'
                formspec[#formspec + 1] = 'listring[detached:' .. quiver_id .. ';main]'
                formspec[#formspec + 1] = 'listring[current_player;main]'
            else
                formspec[#formspec + 1] = 'listring[current_player;x_bows:quiver_inv]'
                formspec[#formspec + 1] = 'listring[current_player;main]'
            end

            return {
                formspec = table.concat(formspec, '')
            }
        end
    })

    unified_inventory.register_button('x_bows:quiver_page', {
        type = 'image',
        image = "x_bows_bow_wood_charged.png",
        tooltip = 'X Bows',
    })
end

function XBowsQuiver.show_3d_quiver(self, player, props)
    if not XBows.settings.x_bows_show_3d_quiver or not XBows.player_api then
        return
    end

    local _props = props or {}
    local p_name = player:get_player_name()
    local quiver_texture = 'x_bows_quiver_mesh.png'
    local player_textures

    if _props.is_empty then
        quiver_texture = 'x_bows_quiver_empty_mesh.png'
    end

    if self.skinsdb then
        core.after(1, function(v_player)
            if not v_player then
                return
            end

            local textures = player_api.get_textures(v_player)

            ---cleanup
            for index, value in ipairs(textures) do
                if value == 'x_bows_quiver_blank_mesh.png' or value == 'x_bows_quiver_mesh.png'
                    or value == 'x_bows_quiver_empty_mesh.png'
                then
                    table.remove(textures, index)
                end
            end

            table.insert(textures, quiver_texture)

            player_textures = textures

            if player_textures then
                if _props.is_empty and not self.quiver_empty_state[v_player:get_player_name()] then
                    self.quiver_empty_state[v_player:get_player_name()] = true
                    player_api.set_textures(v_player, player_textures)
                elseif not _props.is_empty and self.quiver_empty_state[v_player:get_player_name()] then
                    self.quiver_empty_state[v_player:get_player_name()] = false
                    player_api.set_textures(v_player, player_textures)
                end
            end
        end, player)

        return
    elseif self._3d_armor then
        core.after(0.1, function(v_name)
            local v_player = core.get_player_by_name(v_name)
            if not v_player or not v_player:is_valid() then
                return
            end

            if not armor or not armor.textures or not armor.textures[v_name] then
                return
            end

            player_textures = {
                armor.textures[v_name].skin,
                armor.textures[v_name].armor,
                armor.textures[v_name].wielditem,
                quiver_texture
            }

            if _props.is_empty and not self.quiver_empty_state[v_name] then
                self.quiver_empty_state[v_name] = true
                player_api.set_textures(v_player, player_textures)
            elseif not _props.is_empty and self.quiver_empty_state[v_name] then
                self.quiver_empty_state[v_name] = false
                player_api.set_textures(v_player, player_textures)
            end
        end, p_name)

        return
    elseif self.u_skins then
        local u_skin_texture = u_skins.u_skins[p_name]

        player_textures = {
            u_skin_texture .. '.png',
            quiver_texture
        }
    elseif self.wardrobe and wardrobe.playerSkins and wardrobe.playerSkins[p_name] then
        player_textures = {
            wardrobe.playerSkins[p_name],
            quiver_texture
        }
    else
        local textures = player_api.get_textures(player)

        ---cleanup
        for index, value in ipairs(textures) do
            if value == 'x_bows_quiver_blank_mesh.png' or value == 'x_bows_quiver_mesh.png'
                or value == 'x_bows_quiver_empty_mesh.png'
            then
                table.remove(textures, index)
            end
        end

        table.insert(textures, quiver_texture)

        player_textures = textures
    end

    if player_textures then
        if _props.is_empty and not self.quiver_empty_state[player:get_player_name()] then
            self.quiver_empty_state[player:get_player_name()] = true
            player_api.set_textures(player, player_textures)
        elseif not _props.is_empty and self.quiver_empty_state[player:get_player_name()] then
            self.quiver_empty_state[player:get_player_name()] = false
            player_api.set_textures(player, player_textures)
        end
    end
end

function XBowsQuiver.hide_3d_quiver(self, player)
    if not XBows.settings.x_bows_show_3d_quiver or not XBows.player_api then
        return
    end

    local p_name = player:get_player_name()
    local player_textures

    if self.skinsdb then
        core.after(1, function(v_name)
            local v_player = core.get_player_by_name(v_name)
            if not v_player then
                return
            end

            local textures = player_api.get_textures(v_player)

            ---cleanup
            for index, value in ipairs(textures) do
                if value == 'x_bows_quiver_mesh.png' or value == 'x_bows_quiver_blank_mesh.png'
                    or value == 'x_bows_quiver_empty_mesh.png'
                then
                    table.remove(textures, index)
                end
            end

            table.insert(textures, 'x_bows_quiver_blank_mesh.png')

            player_textures = textures

            if player_textures then
                player_api.set_textures(v_player, player_textures)
            end
        end, p_name)

        return
    elseif self._3d_armor then
        core.after(0.1, function(v_name)
            local v_player = core.get_player_by_name(v_name)
            if not v_player or not v_player:is_valid() then
                return
            end

            if not armor or not armor.textures or not armor.textures[v_name] then
                return
            end

            player_textures = {
                armor.textures[v_name].skin,
                armor.textures[v_name].armor,
                armor.textures[v_name].wielditem,
                'x_bows_quiver_blank_mesh.png'
            }

            player_api.set_textures(v_player, player_textures)
        end, p_name)

        return
    elseif self.u_skins then
        local u_skin_texture = u_skins.u_skins[p_name]

        player_textures = {
            u_skin_texture .. '.png',
            'x_bows_quiver_blank_mesh.png'
        }
    elseif self.wardrobe and wardrobe.playerSkins and wardrobe.playerSkins[p_name] then
        player_textures = {
            wardrobe.playerSkins[p_name],
            'x_bows_quiver_blank_mesh.png'
        }
    else
        local textures = player_api.get_textures(player)

        ---cleanup
        for index, value in ipairs(textures) do
            if value == 'x_bows_quiver_mesh.png' or value == 'x_bows_quiver_blank_mesh.png'
                or value == 'x_bows_quiver_empty_mesh.png'
            then
                table.remove(textures, index)
            end
        end

        table.insert(textures, 'x_bows_quiver_blank_mesh.png')

        player_textures = textures
    end

    if player_textures then
        player_api.set_textures(player, player_textures)
    end
end

---string split to characters
---@param str string
---@return string[] | nil
local function split(str)
    if #str > 0 then
        return str:sub(1, 1), split(str:sub(2))
    end
end

function XBows.show_damage_numbers(self, pos, damage, is_crit, player)
    if not player then
        return
    end

    local player_meta = player:get_meta()

    local x_bows_show_damage_numbers_player = player_meta:get_string('x_bows_show_damage_numbers')
    local x_bows_show_damage_numbers_settings = self.settings.x_bows_show_damage_numbers
    local x_bows_show_damage_numbers_priv = core.check_player_privs(player, 'x_bows_show_damage_numbers')
    x_bows_show_damage_numbers_player = x_bows_show_damage_numbers_player == 'true' and 'true' or 'false'

    if not pos then
        return
    end

    if
        x_bows_show_damage_numbers_player == 'false'
        or (
            x_bows_show_damage_numbers_player == 'true'
            and not x_bows_show_damage_numbers_settings
            and not x_bows_show_damage_numbers_priv
        )
    then
        return
    end

    ---get damage texture
    local dmgstr = tostring(math.round(damage))
    local results = { split(dmgstr) }
    local texture = ''
    local dmg_nr_offset = 0

    for i, value in ipairs(results) do
        if i == 1 then
            texture = texture .. '[combine:' .. 7 * #results .. 'x' .. 9 * #results .. ':0,0=x_bows_dmg_' .. value .. '.png'
        else
            texture = texture .. ':' .. dmg_nr_offset .. ',0=x_bows_dmg_' .. value .. '.png'
        end

        dmg_nr_offset = dmg_nr_offset + 7
    end

    if texture and texture ~= '' then
        local size = 7

        if is_crit then
            size = 14
            texture = texture .. '^[colorize:#FF0000:255'
        else
            texture = texture .. '^[colorize:#FFFF00:127'
        end

        ---show damage texture
        core.add_particlespawner({
            amount = 1,
            time = 0.01,
            minpos = { x = pos.x, y = pos.y + 1, z = pos.z },
            maxpos = { x = pos.x, y = pos.y + 2, z = pos.z },
            minvel = { x = math.random(-1, 1), y = 5, z = math.random(-1, 1) },
            maxvel = { x = math.random(-1, 1), y = 5, z = math.random(-1, 1) },
            minacc = { x = math.random(-1, 1), y = -7, z = math.random(-1, 1) },
            maxacc = { x = math.random(-1, 1), y = -7, z = math.random(-1, 1) },
            minexptime = 2,
            maxexptime = 2,
            minsize = size,
            maxsize = size,
            texture = texture,
            collisiondetection = true,
            glow = 10
        })
    end
end
