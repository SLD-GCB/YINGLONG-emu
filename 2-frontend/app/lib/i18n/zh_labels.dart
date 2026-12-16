/// 中英文对照表：把引擎配置里的英文分组/键名显示成中文。
///
/// 只覆盖常用项；找不到时回落原始键名，保证不会丢信息。
library;

/// 配置分组名（来自 sdl2-config.ini 的 [Section]）
const Map<String, String> zhSections = {
  'Audio': '音频',
  'Controls': '控制',
  'Core': '核心',
  'CPU': 'CPU',
  'Renderer': '图形渲染',
  'Renderer (Advanced)': '图形渲染（高级）',
  'Renderer (Hacks)': '图形渲染（兼容性 Hack）',
  'Renderer (Extensions)': '图形渲染（扩展）',
  'Renderer (Debug)': '图形渲染（调试）',
  'System': '系统',
  'Filesystem': '文件系统',
  'Network': '网络',
  'Web Service': '网络服务',
  'Ui': '界面',
  'UI': '界面',
  'Debug': '调试',
  'Dumping': '导出',
  'Screenshot': '截图',
  'Movie': '录像',
  'Input': '输入',
  'Multiplayer': '联机',
  'Services': '服务',
  'General': '通用',
  'Video': '视频',
  'Audio Core': '音频核心',
};

/// 常用配置键的中文名
const Map<String, String> zhSettings = {
  // 音频
  'volume': '音量',
  'audio_muted': '静音',
  'output_engine': '音频后端',
  'sink_id': '输出设备',
  'audio_output_device_id': '音频输出设备',
  'audio_input_device_id': '音频输入设备',
  'sound_index': '音频模式',
  'dump_audio_commands': '导出音频命令',

  // 核心 / CPU
  'use_multi_core': '启用多核',
  'use_speed_limit': '启用速度限制',
  'speed_limit': '速度限制（%）',
  'slow_speed_limit': '慢速限制（%）',
  'turbo_speed_limit': '加速限制（%）',
  'memory_layout_mode': '内存布局',
  'sync_core_speed': '同步核心频率',
  'cpu_backend': 'CPU 后端',
  'cpu_accuracy': 'CPU 精度',
  'cpu_clock': 'CPU 时钟',
  'use_custom_cpu_ticks': '自定义 CPU 频率',
  'cpu_ticks': 'CPU 频率值',
  'cpu_debug_mode': 'CPU 调试模式',
  'cpuopt_page_tables': '快速页表',
  'cpuopt_unsafe_unfuse_fma': 'FMA 优化（不安全）',
  'cpuopt_unsafe_reduce_fp_error': '浮点误差优化（不安全）',
  'cpuopt_unsafe_ignore_standard_fpcr': '忽略标准 FPCR（不安全）',
  'cpuopt_unsafe_inaccurate_nan': '不精确 NaN（不安全）',
  'cpuopt_unsafe_fastmem_check': '快速内存检查（不安全）',
  'cpuopt_unsafe_ignore_global_monitor': '忽略全局监视（不安全）',

  // 图形
  'renderer_backend': '渲染后端',
  'vulkan_device': 'Vulkan 设备',
  'resolution_setup': '分辨率缩放',
  'scaling_filter': '缩放滤镜',
  'anti_aliasing': '抗锯齿',
  'fullscreen_mode': '全屏模式',
  'aspect_ratio': '画面比例',
  'use_vsync': '垂直同步',
  'vsync_mode': '垂直同步模式',
  'gpu_accuracy': 'GPU 精度',
  'gpu_fence_behavior': 'GPU 栅栏行为',
  'anisotropic_filtering': '各向异性过滤',
  'use_docked_mode': '底座模式',
  'use_disk_shader_cache': '启用磁盘着色器缓存',
  'async_presentation': '异步呈现',
  'use_asynchronous_gpu_emulation': '异步 GPU 模拟',
  'use_reactive_flushing': '反应式刷新',
  'use_vulkan_driver_pipeline_cache': 'Vulkan 驱动管线缓存',
  'texture_compression': '纹理压缩',
  'enable_compute_pipelines': '启用计算管线',
  'use_fsr': '启用 FSR',
  'fsr_sharpness': 'FSR 锐度',

  // 系统
  'online_account': '在线账号（模拟，开启后允许游戏使用本地假账号）',
  'airplane_mode': '飞行模式（开启则禁止联网）',
  'language_index': '系统语言',
  'region_index': '区域',
  'time_zone_index': '时区',
  'rng_seed_enabled': '固定随机种子',
  'rng_seed': '随机种子',
  'use_docked_mode_fake': '强制底座模式',

  // 控制
  'keyboard_enabled': '启用键盘',
  'motion_enabled': '启用体感',
  'enable_accurate_vibrations': '精确震动',
  'controller_navigation': '手柄导航',
  'enable_udp_controller': 'UDP 手柄',
  'enable_joycon_driver': 'Joycon 驱动',
  'enable_procon_driver': 'Pro 手柄驱动',
  'enable_ring_controller': 'Ring-Con',
  'enable_ir_sensor': '红外传感器',
  'disable_wgi_xinput': '禁用 WGI/XInput',
  'enable_raw_input': '原始输入',

  // 界面
  'language': '界面语言',
  'theme': '主题',
  'screenshot_path': '截图目录',
  'game_list_icon_size': '游戏列表图标大小',
  'game_list_row_1': '游戏列表首行',
  'game_list_row_2': '游戏列表次行',
  'confirm_before_closing': '关闭前确认',

  // 文件系统 / 网络
  'use_sdmc': '使用 SD 卡目录',
  'sdmc_directory': 'SD 卡路径',
  'nand_directory': 'NAND 路径',
  'enable_telemetry': '启用遥测',
  'network_enabled': '启用网络',
  'web_api_url': 'Web API 地址',

  // 其余常用项
  'backend': '渲染后端',
  'max_anisotropy': '各向异性过滤',
  'dyna_state': 'Dynarmic 状态',
  'cpuopt_fastmem': '快速内存（fastmem）',
  'cpuopt_fastmem_exclusives': '快速内存独占访问',
  'cpuopt_unsafe_host_mmu': '宿主 MMU（不安全）',
  'cpuopt_block_linking': '块链接优化',
  'cpuopt_return_stack_buffer': '返回栈缓冲',
  'cpuopt_const_prop': '常量传播',
  'cpuopt_context_elimination': '上下文消除',
  'cpuopt_optimize_flags': '标志位优化',
  'cpuopt_global_optimizations': '全局优化',
  'cpuopt_hle_ticks': 'HLE 时间 ticks',
  'cpuopt_ir_size': 'IR 优化',
  'enable_compression': '内存压缩',
  'memory_compression': '内存压缩',
  'vram_usage_mode': '显存使用策略',
  'accelerate_astc': 'ASTC 加速解码',
  'astc_recompression': 'ASTC 重压缩',
  'gpu_unswizzle_chunk_size': 'GPU 反交错块大小',
  'gpu_unswizzle_stream_size': 'GPU 反交错流大小',
  'gpu_unswizzle_texture_size': 'GPU 反交错纹理大小',
  'nvdec_emulation': 'NVDEC 视频解码',
  'fast_cpu_time': '快速 CPU 时间源',
  'fast_gpu_time': '快速 GPU 时间源',
  'enable_pt_boost': 'PT 加速',
  'enable_force_max_clock': '强制最高频率',
  'fsr_sharpening_slider': 'FSR 锐化强度',
  'fsr3_frame_generation': 'FSR3 帧生成',
  'sgsr_quality': 'SGSR 质量',
  'disable_vi_scaling': '禁用 VI 缩放',
  'enable_screenshot': '允许截图',
  'pause_on_focus_loss': '失焦暂停',
  'use_accuracy_profile': '精度模式配置',
  'custom_rtc': '自定义 RTC',
  'custom_rtc_offset': 'RTC 偏移',
  'use_custom_rtc': '启用自定义 RTC',
  'applet_mode': 'Applet 模式',
  'audio_mode': '音频模式',
  'enable_audio_stretching': '音频变速',
  'enable_sound': '启用声音',
  'output_device': '输出设备',
  'input_device': '输入设备',
  'renderer_force_max_clock': '渲染强制最高频率',
  'force_max_clock': '强制最高频率',

  // 控制（Controls）
  'debug_pad_enabled': '调试手柄',
  'emulate_analog_keyboard': '键盘模拟摇杆',
  'ir_sensor_device': '红外设备',
  'mouse_enabled': '启用鼠标',
  'mouse_panning_deadzone_counterweight': '鼠标平移死区',
  'mouse_panning_decay_strength': '鼠标平移衰减',
  'mouse_panning_min_decay': '鼠标最小衰减',
  'mouse_panning_sensitivity': '鼠标平移灵敏度',
  'mouse_panning_x_sensitivity': '鼠标横向灵敏度',
  'mouse_panning_y_sensitivity': '鼠标纵向灵敏度',
  'pause_tas_on_load': '加载时暂停 TAS',
  'random_amiibo_id': '随机 Amiibo ID',
  'tas_enable': '启用 TAS',
  'tas_loop': 'TAS 循环播放',
  'tas_show_recording_dialog': 'TAS 录制对话框',
  'touch_device': '触摸设备区域',
  'touch_from_button_map': '按键映射触摸',
  'touchscreen_angle': '触摸屏角度',
  'touchscreen_diameter_x': '触摸屏横向直径',
  'touchscreen_diameter_y': '触摸屏纵向直径',
  'touchscreen_enabled': '启用触摸屏',
  'udp_input_servers': 'UDP 输入服务器',
  'vibration_enabled': '启用震动',

  // 数据存储（Data Storage）
  'dump_directory': '导出目录',
  'ext_content_from_game_dirs': '从游戏目录读取附加内容',
  'gamecard_current_game': '游戏卡是否为当前游戏',
  'gamecard_inserted': '插入游戏卡',
  'gamecard_path': '游戏卡路径',
  'load_directory': 'Mod/加载目录',
  'save_directory': '存档目录',
  'tas_directory': 'TAS 目录',
  'use_virtual_sd': '使用虚拟 SD 卡',

  // 调试（Debugging）
  'disable_macro_hle': '禁用 Macro HLE',
  'disable_macro_jit': '禁用 Macro JIT',
  'disable_web_applet': '禁用网页 Applet',
  'dump_exefs': '导出 ExeFS',
  'dump_nso': '导出 NSO',
  'enable_all_controllers': '启用所有控制器',
  'enable_fs_access_log': '文件访问日志',
  'gdbstub_port': 'GDB 端口',
  'gpu_log_driver_debug': 'GPU 驱动调试日志',
  'gpu_log_level': 'GPU 日志级别',
  'gpu_log_memory_tracking': 'GPU 内存跟踪日志',
  'gpu_log_ring_buffer_size': 'GPU 环形缓冲大小',
  'gpu_log_shader_dumps': '着色器导出日志',
  'gpu_log_vulkan_calls': 'Vulkan 调用日志',
  'perform_vulkan_check': 'Vulkan 兼容性检查',
  'quest_flag': 'Quest 模式',
  'record_frame_times': '记录帧时间',
  'serial_battery': '串口电量',
  'serial_unit': '串口单元',
  'use_auto_stub': '自动 Stub 服务',
  'use_debug_asserts': '调试断言',
  'use_dev_keys': '开发密钥',
  'use_gdbstub': '启用 GDB 调试',

  // CPU 补充
  'cpuopt_fast_dispatcher': '快速服务分发',
  'cpuopt_ignore_memory_aborts': '忽略内存中止',
  'cpuopt_misc_ir': '杂项 IR 优化',
  'cpuopt_recompile_exclusives': '重编译独占指令',
  'cpuopt_reduce_misalign_checks': '减少未对齐检查',
};

/// 分组中文名
String zhSection(String name) => zhSections[name] ?? name;

/// 玩家 N 的字段后缀
const Map<String, String> zhPlayerFields = {
  'connected': '已连接',
  'profile_name': '配置文件名',
  'type': '控制器类型',
  'vibration_strength': '震动强度',
  'body_color_left': '左体颜色',
  'body_color_right': '右体颜色',
  'button_color_left': '左按钮颜色',
  'button_color_right': '右按钮颜色',
};

/// 配置项中文名（找不到回落原始键名）
String zhSetting(String key) {
  final direct = zhSettings[key];
  if (direct != null) return direct;

  // player_N_xxx → 玩家N xxx
  final player = RegExp(r'^player_(\d+)_(.+)$').firstMatch(key);
  if (player != null) {
    final index = int.tryParse(player.group(1)!) ?? 0;
    final suffix = zhPlayerFields[player.group(2)!] ?? player.group(2)!;
    return '玩家 ${index + 1} · $suffix';
  }
  return key;
}
