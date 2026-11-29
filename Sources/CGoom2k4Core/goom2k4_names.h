/* NullPlayer port: Goom 2k4's external symbols, prefixed so they do not collide with the
 * Goom2k26 core (CGoomCore), which exports most of the same names. Package.swift force-includes
 * this into every file of the target, so definitions and uses agree. A name left out here that
 * both cores define fails the link as a duplicate symbol. Regenerate with `nm -gU` over the
 * compiled objects (see skills/goom-port § Goom 2k4). */
#ifndef GOOM2K4_NAMES_H
#define GOOM2K4_NAMES_H
#define BLACK goom2k4_BLACK
#define BLUE goom2k4_BLUE
#define convolve_create goom2k4_convolve_create
#define cos256 goom2k4_cos256
#define cpu_flavour goom2k4_cpu_flavour
#define cpu_number goom2k4_cpu_number
#define draw_line goom2k4_draw_line
#define evaluate_sound goom2k4_evaluate_sound
#define flying_star_create goom2k4_flying_star_create
#define gfont_load goom2k4_gfont_load
#define goom_close goom2k4_goom_close
#define goom_draw_text goom2k4_goom_draw_text
#define goom_init goom2k4_goom_init
#define goom_lines_draw goom2k4_goom_lines_draw
#define goom_lines_free goom2k4_goom_lines_free
#define goom_lines_init goom2k4_goom_lines_init
#define goom_lines_set_res goom2k4_goom_lines_set_res
#define goom_lines_switch_to goom2k4_goom_lines_switch_to
#define goom_plugin_parameters goom2k4_goom_plugin_parameters
#define goom_random_free goom2k4_goom_random_free
#define goom_random_init goom2k4_goom_random_init
#define goom_random_update_array goom2k4_goom_random_update_array
#define goom_secure_b_param goom2k4_goom_secure_b_param
#define goom_secure_f_feedback goom2k4_goom_secure_f_feedback
#define goom_secure_f_param goom2k4_goom_secure_f_param
#define goom_secure_i_feedback goom2k4_goom_secure_i_feedback
#define goom_secure_i_param goom2k4_goom_secure_i_param
#define goom_secure_param goom2k4_goom_secure_param
#define goom_secure_s_param goom2k4_goom_secure_s_param
#define goom_set_list_param_value goom2k4_goom_set_list_param_value
#define goom_set_resolution goom2k4_goom_set_resolution
#define goom_set_screenbuffer goom2k4_goom_set_screenbuffer
#define goom_set_str_param_value goom2k4_goom_set_str_param_value
#define goom_update goom2k4_goom_update
#define GREEN goom2k4_GREEN
#define grid3d_draw goom2k4_grid3d_draw
#define grid3d_new goom2k4_grid3d_new
#define grid3d_update goom2k4_grid3d_update
#define ifs_visualfx_create goom2k4_ifs_visualfx_create
#define ORANGE goom2k4_ORANGE
#define plugin_info_add_visual goom2k4_plugin_info_add_visual
#define plugin_info_init goom2k4_plugin_info_init
#define pointFilter goom2k4_pointFilter
#define RED goom2k4_RED
#define sin256 goom2k4_sin256
#define surf3d_rotate goom2k4_surf3d_rotate
#define surf3d_translate goom2k4_surf3d_translate
#define tentacle_fx_create goom2k4_tentacle_fx_create
#define the_font goom2k4_the_font
#define v3d_to_v2d goom2k4_v3d_to_v2d
#define VIOLET goom2k4_VIOLET
#define WHITE goom2k4_WHITE
#define YELLOW goom2k4_YELLOW
#define zoom_filter_c goom2k4_zoom_filter_c
#define zoomFilterFastRGB goom2k4_zoomFilterFastRGB
#define zoomFilterVisualFXWrapper_create goom2k4_zoomFilterVisualFXWrapper_create
#endif
