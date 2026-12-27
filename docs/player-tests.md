# Rust player tests and their Blood counterparts

```
Every Rust test is in window-tests.tsv; this is the player part of it, by file

Rust test -> Blood test (pkg/player unless a package is named)

engine/src/tests/player.rs (player.rs)
ids_are_passed_as_json_so_they_cannot_run_script -> script_tests: ids are passed as JSON so they cannot run script
commands_run_in_order_after_setup_and_are_ticked_before_a_snapshot -> run_tests: commands run in order after setup and are ticked before a snapshot
waker_fires_once_per_snapshot_and_unchanged_state_sends_none -> run_tests: the bell rings once per snapshot and an unchanged state sends none
snapshots_use_native_time_and_map_errors_redacted -> run_tests: snapshots use native time and map errors, with the tokens masked
the_snapshot_position_is_the_item_relative_time_not_the_element_clock -> run_tests: the snapshot position is the item's own time, not the element's clock
a_state_read_error_mid_song_is_a_playback_error_that_clears_on_the_next_good_read -> run_tests: same name
the_snapshot_carries_musickits_shuffle_and_repeat_modes_defaulting_to_off -> run_tests: the snapshot carries MusicKit's shuffle and repeat modes, off by default
the_snapshot_carries_the_queue_window_from_the_current_item -> run_tests: same name
an_engine_that_cannot_start_reports_load_failed_once -> run_tests: an engine that cannot start reports a load failure once
a_rise_in_applied_is_sent_at_once_not_at_the_next_interval -> run_tests: same name
a_long_engine_wait_does_not_hold_back_the_next_snapshot -> run_tests: same name
dropping_the_command_sender_stops_the_player -> run_tests: same name
an_unchanged_state_is_never_resent_so_an_idle_player_wakes_nothing -> run_tests: same name
dropping_the_snapshot_receiver_stops_the_player_at_its_next_snapshot -> run_tests: same name
a_panicking_engine_sends_a_last_error_and_wakes -> does not apply: a Blood trap ends the process; there is no unwinding to send a last snapshot from
config_debug_never_prints_tokens_or_the_redact_list -> boot_tests: the config never prints a token, and the default loads Apple's own musickit.js over https (tokens are not in Config at all)
a_start_whose_position_never_moves_raises_an_error_within_the_bound_and_clears_when_it_moves -> run_tests: same name
advancing_playback_a_pause_and_a_seek_after_playback_started_never_raise_it -> run_tests: same name

engine/src/tests/player_js.rs (player.js), all in script_tests
commands_wait_for_sign_in_then_run_in_arrival_order -> same name
a_newer_set_queue_supersedes_one_still_waiting_and_play_uses_it -> same name
a_hung_last_command_is_never_applied_until_another_command_arrives -> same name
a_hung_set_queue_holds_later_commands_only_until_the_bound -> same name
playback_errors_survive_skipped_steps_and_clear_on_the_next_success -> same name
losing_sign_in_or_a_preview_only_account_stops_playback -> same name
play_later_appends_after_the_queue_and_is_skipped_once_the_queue_failed -> same name
the_queue_window_reads_the_public_queue_and_jumps_only_to_the_item_shown -> same name
shuffle_and_repeat_use_musickits_public_modes_and_the_queue_window_follows_the_shuffled_order -> same name
a_new_queue_waits_for_a_top_up_in_flight_but_a_pause_does_not -> same name
a_transient_storefront_failure_is_retried_twice_then_reports_a_load_failure_not_sign_in -> same name (also times both waits)
a_storefront_failure_that_clears_on_retry_still_signs_in_and_plays -> same name, case 500
a_storefront_403_that_clears_on_retry_still_signs_in_and_plays -> the test above, case 403
a_storefront_401_asks_for_sign_in_without_retrying -> same name
a_persistent_storefront_403_asks_for_sign_in_after_three_calls -> same name
an_unauthorized_user_asks_for_sign_in_without_calling_the_storefront -> same name
the_storefront_check_gives_up_at_one_overall_deadline_whether_it_hangs_or_keeps_failing -> same name
a_storefront_403_that_outlasts_the_deadline_still_asks_for_sign_in -> same name

engine/src/tests/runtime.rs (runtime.rs), all ported earlier
random_values_never_fall_back_to_zeros_when_no_file_can_be_opened -> does not apply: the source is /dev/urandom through a file in Rust; Blood asks the kernel without opening one and throws when refused
scripts_are_hashed_as_fetched_and_truncation_happens_in_memory_only -> js: same name
navigator_reports_bramleys_own_user_agent_and_origin -> js: same name
redact_removes_known_secrets_and_anything_jwt_shaped, redact_catches_cut_and_percent_encoded_secrets -> js: same names
failing_platform_callbacks_print_redacted_errors -> js and engine: failing platform callbacks keep redacted errors
a_paused_element_sleeps_until_the_next_timer_and_a_playing_one_keeps_pumping -> engine: same name
a_request_in_flight_keeps_the_engine_polling_until_it_lands -> engine: same name
a_task_queued_by_one_completion_runs_before_the_next_completion_is_dispatched -> js: same name
a_task_queued_by_a_media_event_runs_before_the_next_completion_is_dispatched -> engine: same name
an_aborted_request_does_not_keep_the_engine_polling -> engine: same name
the_cdm_trace_shows_key_and_message_counts_never_key_ids_or_message_text -> does not apply: the CDM trace is a Rust debugging feature that Blood does not have

engine/tests/playback.rs
plays_widevine_hls_end_to_end_into_a_null_sink -> pkg/engine/play.sh angel
ten_back_to_back_tracks_hold_memory -> pkg/engine/play.sh tracks
plays_widevine_cbcs_audio_end_to_end_into_a_null_sink -> pkg/engine/play.sh cbcs, and pkg/player/gate.sh through the player thread
plays_a_full_apple_music_song_through_musickit_js -> does not apply: needs a real sign-in (issue 7); live.sh play runs the same path against a stand-in
a_bad_song_id_is_a_playback_error_within_15_seconds -> does not apply: needs a real sign-in (issue 7); how such an error reaches the player is in script_tests: playback errors survive skipped steps and clear on the next success

app/src/tests.rs, playback.rs (all in playback_tests)
no_player_is_spawned_until_the_first_play_action -> same name
signed_out_shows_the_banner_and_never_spawns -> same name
actions_map_to_commands -> same name
queue_actions_send_in_order_and_a_top_up_runs_in_the_background -> same name
play_in_starts_the_engine_on_its_queue_at_the_start_index_unless_signed_out -> same name
shuffle_sets_the_container_then_shuffles_and_the_next_play_unshuffles -> same name
a_chosen_shuffle_and_repeat_reach_the_engine_and_survive_the_next_play -> same name
status_reports_shuffle_and_repeat_from_the_engine_and_off_before_it_starts -> shuffle and repeat are off before the engine starts and then follow its snapshots (state only; the status JSON is the app's)
shown_state_holds_until_a_snapshot_has_applied_the_command -> same name
a_hung_last_command_releases_the_hold_after_the_limit_without_progress -> same name
a_held_command_names_when_its_hold_ends_and_nothing_once_applied -> same name
a_lingering_playback_error_does_not_release_a_newer_hold -> same name
sign_in_needed_releases_the_hold_shows_the_banner_and_shuts_the_engine_down -> same name
a_load_failure_drops_the_engine_without_signing_out_and_the_next_play_starts_a_fresh_one -> same name
a_playback_error_mid_song_keeps_the_engine -> same name
a_late_startup_check_answer_neither_signs_a_signed_in_user_out_nor_touches_the_engine -> same name
boot_noentry_does_not_replace_an_earlier_reason -> a missing token found while starting does not replace an earlier reason
every_way_of_becoming_signed_out_records_its_reason_and_signing_in_clears_it -> same name
a_click_on_a_dead_player_still_shows_its_last_error -> same name
a_failed_start_shows_its_error_a_vanished_token_reads_as_sign_in_and_play_retries -> same name
a_volume_set_before_the_first_play_is_kept_and_reaches_the_engine_before_the_queue -> same name
a_playback_error_other_than_sign_in_outranks_the_developer_banner -> `core: a rejected developer token is a banner that still offers sign-in, and fails a search`
a_macos_play_failure_shows_plain_text_while_status_keeps_the_raw_reason -> does not apply: macOS only: the text of a system player error
a_command_past_its_deadline_is_never_applied_and_reports_an_error -> `mcp: a command past its deadline is never applied and reports an error`
a_request_queued_behind_a_stalled_one_is_never_applied_after_its_client_gave_up -> `desk: a request queued behind a stalled one is never applied after its client gave up`
requests_drained_in_time_are_both_applied -> `desk: requests drained in time are both applied`
cli_play_while_signed_out_is_refused_and_spawns_nothing -> `core: play is refused while signed out and starts no player`
cli_round_trip_acks_each_command_with_the_seq_it_was_assigned -> `core: each command is acknowledged with its number, and status follows the player`
the_volume_is_set_from_the_cli_shown_in_status_and_survives_a_relaunch -> `core: a volume set over the socket shows at once and is on disk after an immediate quit`

app/src/tests.rs, main.rs boot
boot_redacts_the_real_tokens_and_a_missing_user_token_is_signed_out -> boot_tests: boot hands over the stored tokens, prints neither, and a missing user token is signed out
a_blank_user_token_is_signed_out_like_boot_sees_it -> app: a blank user token is signed out
every_app_feature_carries_a_marker_and_release_unwinds -> `hooks`, check: carries only:  (Blood has separate programs, not Cargo features; their markers are checked. Unwinding does not apply)

app/src/tests.rs, parked.rs (parked_tests)
only_a_window_with_a_sliver_on_every_display_counts_as_parked -> same name
a_window_on_a_display_gets_every_engine_wake_at_once -> same name
a_parked_window_never_gets_more_than_one_slow_engine_wake_however_often_the_engine_calls -> same name
a_parked_window_asks_only_for_the_slow_wake_while_playing_yet_its_logic_still_runs -> `core: a playing song wakes the app each second, less often parked, and never hidden`
a_window_on_a_display_keeps_the_playing_tick_and_leaving_the_parked_spot_repaints_at_once -> `core: a playing song wakes the app each second, less often parked, and never hidden`
a_parked_and_hidden_window_keeps_the_plain_engine_wake -> does not apply: parking needs the list of displays, which Rust leaves empty on Linux, so a window is never parked there
a_parked_paused_player_still_gets_a_slow_wake_for_playback_resumed_elsewhere -> `core: a playing song wakes the app each second, less often parked, and never hidden`
the_window_rect_is_scaled_by_the_zoom_factor_before_it_meets_the_displays -> does not apply: parking needs the list of displays, which Rust leaves empty on Linux, so a window is never parked there
a_status_request_is_answered_from_the_current_snapshot_while_parked -> does not apply: parking needs the list of displays, which Rust leaves empty on Linux, so a window is never parked there

New, with no Rust original
script_tests: player.js is Rust Bramley's file, byte for byte
playback_tests: after sign-out every command is refused ...; a player that vanishes before it answers is a failed start; a playback error is shown as it is ...
boot_tests: a missing developer token or a locked keyring is a failed start, not a sign-out
thread_tests: the player thread loads MusicKit by a script tag ...; a script that does not load ...; the spawner reads the stored tokens on the player's own thread
```
