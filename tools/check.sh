#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
engine="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [ ! -x "$engine" ]; then
    engine="$(command -v godot || command -v godot4 || true)"
fi
if [ -z "$engine" ]; then
    echo "Install Godot 4.8 or set GODOT to its executable." >&2
    exit 1
fi
log="$(mktemp)"
trap 'rm -f "$log"' EXIT
run_check() {
    # The editor may return zero even when a nested scene had a script error.
    if ! "$engine" --path . "$@" > "$log" 2>&1 || grep -qE 'ERROR:|ObjectDB instances were leaked|^FAIL([ :])' "$log"; then
        cat "$log" >&2
        exit 1
    fi
    case " $* " in
        *" --script "*)
            if ! grep -qE '^PASS([ :])' "$log"; then
                cat "$log" >&2
                echo "No completed test in $*" >&2
                exit 1
            fi ;;
    esac
    grep -E '^PASS([ :])|^(NET|SIM|LOAD)_RESULT ' "$log" || true
}
run_check --headless --import
run_check --headless --quit-after 4
run_check --headless --script res://tests/input.gd
run_check --headless --fixed-fps 70 --script res://tests/gamepad.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/gamepad.gd -- --touch --mute
run_check --headless --script res://tests/gyro_aim.gd
run_check --headless --fixed-fps 70 --script res://tests/gyro_input.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/front_menu.gd
run_check --headless --fixed-fps 70 --script res://tests/boot.gd
run_check --headless --fixed-fps 70 --script res://tests/menu.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/settings.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/settings.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/graphics.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/low_operator.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/graphics.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/hud_editor.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/hud_priority.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/gear_layout.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/gear_slot.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/device_preview.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/lan_room.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/party_wire.gd
run_check --headless --fixed-fps 70 --script res://tests/presets.gd
run_check --headless --fixed-fps 70 --script res://tests/objective_path.gd
run_check --headless --fixed-fps 70 --script res://tests/point.gd
run_check --headless --fixed-fps 70 --script res://tests/objective_models.gd
run_check --headless --fixed-fps 70 --script res://tests/flags.gd
run_check --headless --fixed-fps 70 --script res://tests/payload.gd
run_check --headless --fixed-fps 70 --script res://tests/custom_rules.gd
run_check --headless --fixed-fps 70 --script res://tests/series_match.gd
run_check --headless --fixed-fps 70 --script res://tests/tournament_bracket.gd
run_check --headless --fixed-fps 70 --script res://tests/tournament_match.gd
run_check --headless --fixed-fps 70 --script res://tests/mission_match.gd
run_check --headless --fixed-fps 70 --script res://tests/series_wire.gd
run_check --headless --fixed-fps 70 --script res://tests/gun_race.gd
run_check --headless --fixed-fps 70 --script res://tests/race_champion.gd
run_check --headless --fixed-fps 70 --script res://tests/chamber.gd
run_check --headless --fixed-fps 70 --script res://tests/short_modes.gd
run_check --headless --fixed-fps 70 --script res://tests/roles.gd
run_check --headless --fixed-fps 70 --script res://tests/survival.gd
run_check --headless --fixed-fps 70 --script res://tests/frag_history.gd
run_check --headless --fixed-fps 70 --script res://tests/skirmish.gd
run_check --headless --fixed-fps 70 --script res://tests/match_honors.gd
run_check --headless --fixed-fps 70 --script res://tests/arena_layout.gd
run_check --headless --fixed-fps 70 --script res://tests/forge_document.gd
run_check --headless --fixed-fps 70 --script res://tests/forge_routes.gd
run_check --headless --fixed-fps 70 --script res://tests/forge_yard.gd
run_check --headless --fixed-fps 70 --script res://tests/forge_walk.gd
run_check --headless --fixed-fps 70 --script res://tests/forge_editor.gd -- --forge-test
run_check --headless --fixed-fps 70 --script res://tests/arena_mobility.gd
run_check --headless --fixed-fps 70 --script res://tests/range_layout.gd
run_check --headless --fixed-fps 70 --script res://tests/range_drill.gd
run_check --headless --fixed-fps 70 --script res://tests/range_target.gd
run_check --headless --fixed-fps 70 --script res://tests/range_session.gd
run_check --headless --fixed-fps 70 --script res://tests/range_flight.gd
run_check --headless --fixed-fps 70 --script res://tests/range_gear.gd
run_check --headless --fixed-fps 70 --script res://tests/range_wood.gd
run_check --headless --fixed-fps 70 --script res://tests/range_balance.gd
run_check --headless --fixed-fps 70 --script res://tests/arena_objectives.gd
run_check --headless --fixed-fps 70 --script res://tests/arena_survey.gd
run_check --headless --fixed-fps 70 --script res://tests/arena_decks.gd
run_check --headless --fixed-fps 70 --script res://tests/story_world.gd
run_check --headless --fixed-fps 70 --script res://tests/royale_zone.gd
run_check --headless --fixed-fps 70 --script res://tests/royale_match.gd
run_check --headless --fixed-fps 70 --script res://tests/royale_wall.gd
run_check --headless --fixed-fps 70 --script res://tests/escape_objective.gd
run_check --headless --fixed-fps 70 --script res://tests/escape_match.gd
run_check --headless --fixed-fps 70 --script res://tests/escape_scrim.gd
run_check --headless --fixed-fps 70 --script res://tests/royale_battle.gd
run_check --headless --fixed-fps 70 --script res://tests/arena_isolation.gd
run_check --headless --fixed-fps 70 --script res://tests/arena_isolation.gd -- --topology world
run_check --headless --fixed-fps 70 --script res://tests/compact_plans.gd
run_check --headless --fixed-fps 70 --script res://tests/terminal_gray.gd
run_check --headless --fixed-fps 70 --script res://tests/terminal_routes.gd
run_check --headless --fixed-fps 70 --script res://tests/factory_routes.gd
run_check --headless --fixed-fps 70 --script res://tests/factory_wood.gd
run_check --headless --fixed-fps 70 --script res://tests/wood_match.gd
run_check --headless --fixed-fps 70 --script res://tests/roofs_routes.gd
run_check --headless --fixed-fps 70 --script res://tests/mall_routes.gd
run_check --headless --fixed-fps 70 --script res://tests/lab_routes.gd
run_check --headless --fixed-fps 70 --script res://tests/original_arenas.gd
run_check --headless --fixed-fps 70 --script res://tests/long_routes.gd
run_check --headless --fixed-fps 70 --script res://tests/long_routes.gd -- --sprint
run_check --headless --fixed-fps 70 --script res://tests/long_sides.gd -- --pairs 1
run_check --headless --fixed-fps 70 --script res://tests/long_exits.gd
run_check --headless --fixed-fps 70 --script res://tests/long_series.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/party_match.gd
run_check --headless --fixed-fps 70 --script res://tests/party_reservations.gd
run_check --headless --fixed-fps 70 --script res://tests/party_resume.gd
run_check --headless --fixed-fps 70 --script res://tests/party_net.gd
run_check --headless --fixed-fps 70 --script res://tests/party_capacity.gd
run_check --headless --script res://tests/room_directory.gd
for test in range_game arena_detail party_name room_access party_lobby party_options party_move party_catalog party_labels party_board tournament_ui tournament_client party_series party_client long_duel race_client infection_client jugger_client survival_client signal_picker mini_map objective_targets mission_targets escape_targets royale_targets royale_watch royale_lobby point_client flag_targets flag_client payload_targets payload_client charge_targets charge_client charge_network ping_client device_client barrier_client mine_client flash_client fire_client knife_controls knife_client medkit_client auto_return original_client slots_client blade_client peek_client arsenal_client hammer_client trade_client series_client spectator highlights evening personal_ui personal_patches personal_finishes skirmish_client last_duel round_replay mode_handoff death_review; do
    run_check --headless --fixed-fps 70 --script "res://tests/$test.gd" -- --mute
    run_check --headless --fixed-fps 70 --script "res://tests/$test.gd" -- --touch --mute
done
run_check --headless --fixed-fps 70 --script res://tests/dust.gd
run_check --headless --fixed-fps 70 --script res://tests/flight.gd
run_check --headless --fixed-fps 70 --script res://tests/steps.gd
run_check --headless --fixed-fps 70 --script res://tests/runner_seams.gd
run_check --headless --fixed-fps 70 --script res://tests/slide.gd
run_check --headless --fixed-fps 70 --script res://tests/mantle.gd
run_check --headless --fixed-fps 70 --script res://tests/ballistics.gd
run_check --headless --fixed-fps 70 --script res://tests/ordnance.gd
run_check --headless --fixed-fps 70 --script res://tests/thrown.gd
run_check --headless --fixed-fps 70 --script res://tests/ordnance_fields.gd
run_check --headless --fixed-fps 70 --script res://tests/device_wire.gd
run_check --headless --fixed-fps 70 --script res://tests/device_fragments.gd
run_check --headless --fixed-fps 70 --script res://tests/device_rejoin.gd
run_check --headless --fixed-fps 70 --script res://tests/device_sync.gd
run_check --headless --fixed-fps 70 --script res://tests/device_match.gd
run_check --headless --fixed-fps 70 --script res://tests/bolt_match.gd
run_check --headless --fixed-fps 70 --script res://tests/hammer_match.gd
run_check --headless --fixed-fps 70 --script res://tests/barrage_bots.gd
run_check --headless --fixed-fps 70 --script res://tests/room_barrier.gd
run_check --headless --fixed-fps 70 --script res://tests/room_mine.gd
run_check --headless --fixed-fps 70 --script res://tests/room_flash.gd
run_check --headless --fixed-fps 70 --script res://tests/room_fire.gd
run_check --headless --fixed-fps 70 --script res://tests/room_medkit.gd
run_check --headless --fixed-fps 70 --script res://tests/throwing_knife.gd
run_check --headless --fixed-fps 70 --script res://tests/mine_blast.gd
run_check --headless --fixed-fps 70 --script res://tests/field_mine.gd
run_check --headless --fixed-fps 70 --script res://tests/field_barrier.gd
run_check --headless --fixed-fps 70 --script res://tests/device_maps.gd
run_check --headless --fixed-fps 70 --script res://tests/ordnance_mesh.gd
run_check --headless --fixed-fps 70 --script res://tests/wood_panel.gd
run_check --headless --fixed-fps 70 --script res://tests/ordnance_view.gd
run_check --headless --fixed-fps 70 --script res://tests/ordnance_warmup.gd
run_check --headless --fixed-fps 70 --script res://tests/weapon_balance.gd
run_check --headless --fixed-fps 70 --script res://tests/hit_zones.gd
run_check --headless --fixed-fps 70 --script res://tests/cover_peek.gd
run_check --headless --fixed-fps 70 --script res://tests/loadout.gd
run_check --headless --fixed-fps 70 --script res://tests/item_catalog.gd
run_check --headless --fixed-fps 70 --script res://tests/blade.gd
run_check --headless --fixed-fps 70 --script res://tests/ground.gd
run_check --headless --fixed-fps 70 --script res://tests/ground_order.gd
run_check --headless --fixed-fps 70 --script res://tests/triggers.gd
run_check --headless --fixed-fps 70 --script res://tests/trigger_assist.gd
run_check --headless --fixed-fps 70 --script res://tests/economy.gd
run_check --headless --fixed-fps 70 --script res://tests/weapon_models.gd
run_check --headless --fixed-fps 70 --script res://tests/blade_stroke.gd
run_check --headless --fixed-fps 70 --script res://tests/blade_rival.gd
run_check --headless --fixed-fps 70 --script res://tests/reload_variants.gd
run_check --headless --fixed-fps 70 --script res://tests/reload_special.gd
run_check --headless --fixed-fps 70 --script res://tests/extra_models.gd
run_check --headless --fixed-fps 70 --script res://tests/aim_models.gd
run_check --headless --fixed-fps 70 --script res://tests/aim_touch.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/comfort.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/weapon_hints.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/aim.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/aim.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/armory_ui.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/armory_ui.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/armory_pages.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/armory_tactics.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/armory_devices.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/armory_pages.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/armory_tactics.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/armory_devices.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/armory_lan.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/armory_lan.gd -- --touch --mute --rivet
run_check --headless --fixed-fps 70 --script res://tests/effects.gd
run_check --headless --fixed-fps 70 --script res://tests/touch.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/weapon_selector.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/fire_stick.gd -- --touch --mute
run_check --headless --fixed-fps 10 --script res://tests/arena_response.gd -- --touch --tier high --delay 2 --samples 2
run_check --headless --fixed-fps 70 --script res://tests/arena_recovery.gd -- --touch
run_check --headless --fixed-fps 70 --script res://tests/arena_churn.gd -- --touch
run_check --headless --fixed-fps 70 --script res://tests/arena_recovery.gd -- --touch --high
run_check --headless --fixed-fps 70 --script res://tests/arena_churn.gd -- --touch --high
run_check --headless --fixed-fps 70 --script res://tests/arena_load.gd -- --touch --tier low --seconds 20
for tier in low high; do
    for delay in 0 2 6; do
        run_check --headless --fixed-fps 70 --script res://tests/arena_response.gd -- --touch --tier "$tier" --delay "$delay"
    done
done
run_check --headless --fixed-fps 70 --script res://tests/hud_perf.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/hud_perf.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/shooting.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/protocol.gd
run_check --headless --fixed-fps 70 --script res://tests/combat_events.gd
run_check --headless --fixed-fps 70 --script res://tests/packet_limits.gd
run_check --headless --fixed-fps 70 --script res://tests/object_rates.gd
run_check --headless --fixed-fps 70 --script res://tests/frame_repair.gd
run_check --headless --fixed-fps 70 --script res://tests/command_timing.gd
run_check --headless --fixed-fps 70 --script res://tests/interpolation.gd
run_check --headless --fixed-fps 70 --script res://tests/compat.gd
run_check --headless --fixed-fps 70 --script res://tests/client.gd -- --touch --mute
run_check --headless --script res://tests/server_match.gd
run_check --headless --script res://tests/bot.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/bot_routes.gd
run_check --headless --fixed-fps 70 --script res://tests/duel_learning.gd
run_check --headless --fixed-fps 70 --script res://tests/team_colors.gd
run_check --headless --fixed-fps 70 --script res://tests/objective_map.gd
run_check --headless --fixed-fps 70 --script res://tests/team_signals.gd
run_check --headless --fixed-fps 70 --script res://tests/ping_ray.gd
run_check --headless --fixed-fps 70 --script res://tests/bodies.gd
run_check --headless --fixed-fps 70 --script res://tests/fall_physics.gd
run_check --headless --fixed-fps 70 --script res://tests/team_ui.gd -- --mute
run_check --headless --fixed-fps 70 --script res://tests/team_ui.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/large_ui.gd -- --touch
run_check --headless --fixed-fps 70 --script res://tests/large_spawns.gd
run_check --headless --fixed-fps 70 --script res://tests/squads.gd
run_check --headless --fixed-fps 70 --script res://tests/team_senses.gd
run_check --headless --fixed-fps 70 --script res://tests/solo_bots.gd
run_check --headless --fixed-fps 70 --script res://tests/personal_log.gd
run_check --headless --fixed-fps 70 --script res://tests/arena_twin_lanes.gd
run_check --headless --fixed-fps 70 --script res://tests/arena_twin_lanes.gd -- --worlds
run_check --headless --fixed-fps 70 --script res://tests/team_lanes.gd
run_check --headless --fixed-fps 70 --script res://tests/team_engagement.gd
run_check --headless --fixed-fps 70 --script res://tests/team_orders.gd
run_check --headless --fixed-fps 70 --script res://tests/team_objectives.gd
run_check --headless --fixed-fps 70 --script res://tests/team_infection.gd
run_check --headless --fixed-fps 70 --script res://tests/team_wave.gd
run_check --headless --fixed-fps 70 --script res://tests/team_rescue.gd
run_check --headless --fixed-fps 70 --script res://tests/team_extract.gd
run_check --headless --fixed-fps 70 --script res://tests/team_point.gd
run_check --headless --fixed-fps 70 --script res://tests/team_flag.gd
run_check --headless --fixed-fps 70 --script res://tests/team_flag_battle.gd
run_check --headless --fixed-fps 70 --script res://tests/team_charge.gd
run_check --headless --fixed-fps 70 --script res://tests/charge_budget.gd
run_check --headless --fixed-fps 70 --script res://tests/charge_match.gd
run_check --headless --fixed-fps 70 --script res://tests/charge_sites.gd
run_check --headless --fixed-fps 70 --script res://tests/charge_five.gd
run_check --headless --fixed-fps 70 --script res://tests/charge_four.gd
run_check --headless --fixed-fps 70 --script res://tests/team_payload.gd
run_check --headless --fixed-fps 70 --script res://tests/team_weapons.gd
run_check --headless --fixed-fps 70 --script res://tests/team_cover.gd
run_check --headless --fixed-fps 70 --script res://tests/team_pairs.gd
run_check --headless --fixed-fps 70 --script res://tests/teams.gd
run_check --headless --fixed-fps 70 --script res://tests/team_client.gd -- --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/team_routes.gd -- --all
run_check --headless --script res://tests/spatial.gd
run_check --headless --audio-driver Dummy --max-fps 160 --script res://tests/hit_tones.gd -- --mix
run_check --headless --script res://tests/weapon_audio.gd
run_check --headless --script res://tests/ordnance_audio.gd
run_check --headless --script res://tests/wood_visual.gd
run_check --headless --script res://tests/device_audio.gd
run_check --headless --script res://tests/mine_audio.gd
run_check --headless --fixed-fps 70 --script res://tests/systems.gd
run_check --headless --fixed-fps 70 --script res://tests/route.gd
run_check --headless --fixed-fps 70 --script res://tests/intake_route.gd
run_check --headless --fixed-fps 70 --script res://tests/foundry_route.gd
run_check --headless --fixed-fps 70 --script res://tests/uplink_layout.gd
run_check --headless --fixed-fps 70 --script res://tests/warden.gd
run_check --headless --fixed-fps 70 --script res://tests/uplink_route.gd
run_check --headless --fixed-fps 70 --script res://tests/uplink_route.gd -- --south --touch --mute
run_check --headless --fixed-fps 70 --script res://tests/uplink_route.gd -- --plain --mute
run_check --headless --fixed-fps 70 --script res://tests/uplink_route.gd -- --bypass --mute
run_check --headless --fixed-fps 70 --script res://tests/campaign.gd
run_check --headless --fixed-fps 70 --script res://tests/campaign.gd -- --touch --mute
if [ "${1:-}" = "--network" ]; then
    run_check --headless --fixed-fps 70 --script res://tests/match_bench.gd
    # Real ENet sockets use wall time. Accelerating these runs changes delivery.
    run_check --headless --script res://tests/net_path.gd
    run_check --headless --script res://tests/net_path.gd -- --rough
    run_check --headless --script res://tests/net_path.gd -- --rough --burst
    run_check --headless --script res://tests/net_path.gd -- --rough --rivet
    run_check --headless --script res://tests/full_rooms.gd
    run_check --headless --script res://tests/full_rooms.gd -- --rivet
fi
if [ "${1:-}" = "--photos" ]; then
    mkdir -p build/frames
    touch build/.gdignore
    run_check --audio-driver Dummy --resolution 480x270 --disable-vsync --fixed-fps 70 \
        --script res://tests/route.gd -- --photos "$PWD/build/frames"
    run_check --audio-driver Dummy --resolution 960x540 --disable-vsync --fixed-fps 70 \
        --script res://tests/dust.gd -- --photos "$PWD/build/frames"
    run_check --audio-driver Dummy --resolution 1170x540 --disable-vsync --fixed-fps 70 \
        --script res://tests/touch.gd -- --touch --mute --photos "$PWD/build/frames"
    for test in client shooting bot team_ui team_client hud_perf settings party_client fire_stick; do
        run_check --audio-driver Dummy --resolution 1170x540 --disable-vsync --fixed-fps 70 \
            --script "res://tests/$test.gd" -- --touch --mute --photos "$PWD/build/frames"
    done
    echo "Frames in $PWD/build/frames"
fi
