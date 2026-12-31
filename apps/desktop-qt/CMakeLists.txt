find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Network Quick QuickControls2 QuickDialogs2 ShaderTools LinguistTools)
if(MIAOPIC_BUILD_TESTS)
    find_package(Qt6 6.8 REQUIRED COMPONENTS Test)
endif()

# Qt 6.8.x 的 FindWrapOpenGL.cmake 在 macOS 上无条件把 AGL.framework 加进 WrapOpenGL 的链接库：
# find_library 能在运行系统的 /System/Library/Frameworks 下找到 AGL 的空壳目录，
# 但新版 macOS SDK 已彻底移除 AGL，链接器按 SDK 找不到，报 `ld: framework 'AGL' not found`。
# 以「链接用的 SDK 里有没有 AGL」为准：没有就把这一项摘掉（本工程在 macOS 上走 Metal，不依赖 AGL）。
if(APPLE AND TARGET WrapOpenGL::WrapOpenGL)
    set(_miaopic_macos_sdk "${CMAKE_OSX_SYSROOT}")
    if(NOT IS_DIRECTORY "${_miaopic_macos_sdk}")
        # CMake 4 起 CMAKE_OSX_SYSROOT 默认为空（或只是 SDK 名），向 xcrun 问编译器实际使用的 SDK 路径。
        execute_process(
            COMMAND xcrun --show-sdk-path
            OUTPUT_VARIABLE _miaopic_macos_sdk
            OUTPUT_STRIP_TRAILING_WHITESPACE
            ERROR_QUIET
        )
    endif()
    if(IS_DIRECTORY "${_miaopic_macos_sdk}"
       AND NOT EXISTS "${_miaopic_macos_sdk}/System/Library/Frameworks/AGL.framework")
        get_target_property(_miaopic_wrap_gl_libs WrapOpenGL::WrapOpenGL INTERFACE_LINK_LIBRARIES)
        if(_miaopic_wrap_gl_libs)
            list(FILTER _miaopic_wrap_gl_libs EXCLUDE REGEX "(^-framework AGL$|/AGL\\.framework$)")
            set_target_properties(WrapOpenGL::WrapOpenGL PROPERTIES
                INTERFACE_LINK_LIBRARIES "${_miaopic_wrap_gl_libs}")
        endif()
    endif()
endif()

# ---- 界面多语言 ----
# 源码里的文案是简体中文（qsTr / tr 的参数），所以简体中文不需要译文；下面列出的每门语言各有一份译文。
#
# 新增一门语言只需要三步，不用改任何 C++ 或 QML：
#   1. 把语言代码追加到 MIAOPIC_UI_LANGUAGES（写法同 Qt 的区域名：ja、de、fr、pt_BR、zh_TW …）；
#   2. 运行 `cmake --build <构建目录> --target update_translations`，lupdate 会生成 i18n/MiaoPic_<代码>.ts；
#   3. 翻译这份 .ts（Qt Linguist 可以同时打开 MiaoPic_en.ts 作对照）。其中上下文 UiLanguage 下的
#      「简体中文」一条要填这门语言自己的名字（如 日本語），它就是语言列表里显示的名称。
# 程序在运行时从嵌入的资源里枚举可用语言，「跟随系统」也会自动把新语言纳入匹配。
# `MiaoPic --health-check` 会检查每门语言都能加载且填了语言名。
set(MIAOPIC_UI_LANGUAGES en)
qt_standard_project_setup(REQUIRES 6.8
    I18N_SOURCE_LANGUAGE zh_CN
    I18N_TRANSLATED_LANGUAGES ${MIAOPIC_UI_LANGUAGES}
)

# 统一在构建期将 Rust FFI 动态库与伴生工具同步到输出目录一次，
# 消除主程序与多个测试目标并发 POST_BUILD 拷贝同一文件的竞态。
if(MIAOPIC_IS_MULTI_CONFIG)
    set(_miaopic_stage_dir "${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>")
else()
    set(_miaopic_stage_dir "${CMAKE_CURRENT_BINARY_DIR}")
endif()

add_custom_target(miaopic_stage_runtime ALL
    DEPENDS miaopic_ffi_build
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${_miaopic_stage_dir}"
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different
        "${MIAOPIC_FFI_DLL}"
        "${_miaopic_stage_dir}"
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different
        "${MIAOPIC_MCP_BRIDGE}"
        "${_miaopic_stage_dir}"
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different
        "${MIAOPIC_AI_WORKER}"
        "${_miaopic_stage_dir}"
    COMMENT "Staging miaopic_ffi.dll, miaopic-mcp and miaopic-ai-worker into runtime output directory"
)

# 公共桥接与确定性布局索引静态库（无 GUI 依赖，供主程序与测试复用）
add_library(miaopic_bridge STATIC
    src/bridge/EngineHandle.h
    src/bridge/EngineHandle.cpp
    src/bridge/BridgeDispatcher.h
    src/bridge/BridgeDispatcher.cpp
    src/bridge/SafeCallbackRegistry.h
    src/layout/LayoutIndex.h
    src/layout/LayoutIndex.cpp
    src/models/BoardNodesModel.h
    src/models/BoardNodesModel.cpp
    src/models/FolderTreeModel.h
    src/models/FolderTreeModel.cpp
)
add_dependencies(miaopic_bridge miaopic_stage_runtime)

target_include_directories(miaopic_bridge PUBLIC
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
)

target_link_libraries(miaopic_bridge PUBLIC
    Qt6::Core
    Qt6::Qml
    miaopic_ffi
)

if(MSVC)
    target_compile_options(miaopic_bridge PRIVATE /W4 /utf-8)
else()
    target_compile_options(miaopic_bridge PRIVATE -Wall -Wextra)
endif()

# 零协议栈异步图像提供器 + 平台窗口/字体 + RHI 渲染支持库
add_library(miaopic_providers STATIC
    src/providers/MediaCachePrimitives.h
    src/providers/MediaRegistry.h
    src/providers/MediaRegistry.cpp
    src/providers/MediaImageProvider.h
    src/providers/MediaImageProvider.cpp
    src/providers/ColorLutImageProvider.h
    src/providers/ColorLutImageProvider.cpp
    src/platform/DisplayColorProbe.h
    src/platform/DisplayColorProbe.cpp
    src/platform/DisplayTierProbe.h
    src/platform/DisplayTierProbe.cpp
    src/platform/FontLoader.h
    src/platform/FontLoader.cpp
    src/platform/FramelessWindowHelper.h
    src/platform/FramelessWindowHelper.cpp
    src/platform/SystemTrayHelper.h
    src/platform/SystemTrayHelper.cpp
    src/platform/UiLanguage.h
    src/platform/UiLanguage.cpp
    src/rendering/HdrRhiHelpers.h
    src/rendering/HdrUniformMath.h
    src/rendering/SGMaterialBase.h
    src/rendering/SGHdrImageMaterial.h
    src/rendering/SGHdrImageMaterial.cpp
    src/rendering/HdrViewportWindow.h
    src/rendering/HdrViewportWindow.cpp
    src/rendering/SGBoardGridMaterial.h
    src/rendering/SGBoardGridMaterial.cpp
    src/rendering/SGGrayscaleTextureMaterial.h
    src/rendering/SGGrayscaleTextureMaterial.cpp
    src/rendering/SGRoundedThumbMaterial.h
    src/rendering/SGRoundedThumbMaterial.cpp
)

target_include_directories(miaopic_providers PUBLIC
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
)

target_link_libraries(miaopic_providers PUBLIC
    Qt6::Core
    Qt6::Gui
    Qt6::GuiPrivate
    Qt6::Quick
    miaopic_bridge
)

if(WIN32)
    target_link_libraries(miaopic_providers PUBLIC dwmapi gdi32 user32 comctl32 dxgi shell32)
endif()

if(MSVC)
    target_compile_options(miaopic_providers PRIVATE /W4 /utf-8)
else()
    target_compile_options(miaopic_providers PRIVATE -Wall -Wextra)
endif()

# ---- 共享控制器、自定义 Quick Item、AppCoordinator 与 MiaoPic QML 模块静态库 ----
# 主程序、独立烟测程序与全部 Qt 集成测试均直接链接此静态库，彻底消除控制器源码跨 10+ 目标重复编译。
set_source_files_properties(qml/Main.qml PROPERTIES QT_RESOURCE_ALIAS Main.qml)
set_source_files_properties(qml/theme/Theme.qml PROPERTIES
    QT_RESOURCE_ALIAS Theme.qml
    QT_QML_SINGLETON_TYPE TRUE
)
set_source_files_properties(qml/theme/ShortcutRegistry.qml PROPERTIES
    QT_RESOURCE_ALIAS ShortcutRegistry.qml
    QT_QML_SINGLETON_TYPE TRUE
)
set_source_files_properties(qml/theme/SolidIconCatalog.qml PROPERTIES
    QT_RESOURCE_ALIAS SolidIconCatalog.qml
    QT_QML_SINGLETON_TYPE TRUE
)

# 基础极简组件库（Monolith Glass）
set(_qml_components
    qml/components/FolderCardAtlas.qml
    qml/components/GlassFolderCard.qml
    qml/components/GlassSurface.qml
    qml/components/GlassSliderRow.qml
    qml/components/GlassColorSwatchRow.qml
    qml/components/InlineColorPicker.qml
    qml/components/MButton.qml
    qml/components/MConfirmModal.qml
    qml/components/MGlassPopover.qml
    qml/components/MGlassSplitModal.qml
    qml/components/MIcon.qml
    qml/components/MIconButton.qml
    qml/components/MInlineRenameBox.qml
    qml/components/MOptionChipsRow.qml
    qml/components/MPill.qml
    qml/components/MScrollBar.qml
    qml/components/MSettingsRow.qml
    qml/components/MSlidingNavGroup.qml
    qml/components/MStarRatingRow.qml
    qml/components/MText.qml
    qml/components/MTextField.qml
    qml/components/MToggleSwitch.qml
    qml/components/MTooltip.qml
    qml/components/MModal.qml
    qml/components/MWarningCard.qml
    qml/components/MContextMenu.qml
    qml/components/MContextMenuItem.qml
    qml/components/MContextSeparator.qml
    qml/components/FolderColorMenuRow.qml
    qml/components/MToast.qml
    qml/components/DockNoticeBanner.qml
    qml/components/WindowCaptionButtons.qml
)
foreach(_f IN LISTS _qml_components)
    get_filename_component(_name "${_f}" NAME)
    set_source_files_properties("${_f}" PROPERTIES QT_RESOURCE_ALIAS "${_name}")
endforeach()

# 主界面悬浮面板
set(_qml_panels
    qml/panels/GlobalShortcuts.qml
    qml/panels/AppModalsHost.qml
    qml/panels/TopSearchHud.qml
    qml/panels/VisualFilterBar.qml
    qml/panels/HueExplorerBar.qml
    qml/panels/CommandPaletteModal.qml
    qml/panels/DuplicateStudioModal.qml
    qml/panels/BatchExportModal.qml
    qml/panels/LibraryInsightsModal.qml
    qml/panels/OmniBarShell.qml
    qml/panels/OmniHintPopover.qml
    qml/panels/AppSidebar.qml
    qml/panels/LibrarySwitcher.qml
    qml/panels/LibraryManagerModal.qml
    qml/panels/BoardSidebarPanel.qml
    qml/panels/BoardTextDockBar.qml
    qml/panels/BoardImageDockBar.qml
    qml/panels/BoardTextWeightPopover.qml
    qml/panels/BoardTextBoxPopover.qml
    qml/panels/BoardMenuIconBar.qml
    qml/panels/BoardMenuSwatchBar.qml
    qml/panels/BoardLayerOrderRow.qml
    qml/panels/BoardImageCropOverlay.qml
    qml/panels/BoardImageMenu.qml
    qml/panels/BoardMultiMenu.qml
    qml/panels/BoardContextMenu.qml
    qml/panels/BoardShortcuts.qml
    qml/panels/BoardWindow.qml
    qml/panels/SmartFolderPanel.qml
    qml/panels/FolderTreePanel.qml
    qml/panels/TagFilterPanel.qml
    qml/panels/BottomDock.qml
    qml/panels/MultiSelectBar.qml
    qml/panels/FloatingInspector.qml
    qml/panels/InspectorFolders.qml
    qml/panels/FolderPickerPopup.qml
    qml/panels/InspectorExifPanel.qml
    qml/panels/InspectorAiMetaPanel.qml
    qml/panels/InspectorPluginPanel.qml
    qml/panels/PluginActionDialog.qml
    qml/panels/PluginCardItem.qml
    qml/panels/PluginSettingsForm.qml
    qml/panels/PluginImportPreviewCard.qml
    qml/panels/PluginManagerModal.qml
    qml/panels/SyncModal.qml
    qml/panels/TagEditor.qml
    qml/panels/NoteEditor.qml
    qml/panels/LibraryLockModal.qml
    qml/panels/OfflineBanner.qml
    qml/panels/ImportProgressBar.qml
    qml/panels/ImportModal.qml
    qml/panels/TrashConfirmModal.qml
    qml/panels/FolderActionModal.qml
    qml/panels/FolderColorPickerModal.qml
    qml/panels/IndexedFolderActionModal.qml
    qml/panels/AssetFolderSubMenu.qml
    qml/panels/FolderMoveSubMenu.qml
    qml/panels/AssetOpenWithSubMenu.qml
    qml/panels/AssetContextMenu.qml
    qml/panels/ConvertFormatModal.qml
    qml/panels/RenameAssetModal.qml
    qml/panels/CompareOverlay.qml
    qml/panels/PinnedPreviewWindow.qml
    qml/panels/BoardRefsModal.qml
    qml/panels/SystemTrashConfirmModal.qml
    qml/panels/GalleryOverlaysHost.qml
    qml/panels/LightboxOverlay.qml
    qml/panels/LightboxCreativeOverlay.qml
    qml/panels/LightboxCropSearchOverlay.qml
    qml/panels/LightboxBottomBar.qml
    qml/panels/LightboxHdrBar.qml
    qml/panels/LightboxFilmstrip.qml
    qml/panels/PreferencesModal.qml
    qml/panels/PreferencesAppearanceTab.qml
    qml/panels/PreferencesBrowseTab.qml
    qml/panels/PreferencesPerformanceTab.qml
    qml/panels/PreferencesColorTab.qml
    qml/panels/PreferencesWorkflowTab.qml
    qml/panels/PreferencesShortcutsTab.qml
    qml/panels/PreferencesSearchTab.qml
    qml/panels/PreferencesAboutTab.qml
    qml/panels/PreferencesAiTab.qml
    qml/panels/PreferencesLocalAiSection.qml
    qml/panels/PreferencesMcpTab.qml
    qml/panels/AiConfirmModal.qml
    qml/panels/AiDiffPreviewModal.qml
    qml/panels/AiSuggestedTagsModal.qml
    qml/panels/CullingStudioModal.qml
    qml/panels/ReferencePackModal.qml
    qml/panels/WatchInboxModal.qml
    qml/panels/AiChatSidebar.qml
    qml/panels/StackDrawerModal.qml
)
foreach(_f IN LISTS _qml_panels)
    get_filename_component(_name "${_f}" NAME)
    set_source_files_properties("${_f}" PROPERTIES QT_RESOURCE_ALIAS "${_name}")
endforeach()

# 视图页
set(_qml_views
    qml/views/GalleryShellView.qml
    qml/views/SubfolderGridSection.qml
    qml/views/BoardView.qml
    qml/views/BoardNodeItem.qml
    qml/views/BoardToolbar.qml
    qml/views/MasonryCardItem.qml
)
foreach(_f IN LISTS _qml_views)
    get_filename_component(_name "${_f}" NAME)
    set_source_files_properties("${_f}" PROPERTIES QT_RESOURCE_ALIAS "${_name}")
endforeach()

qt_add_library(miaopic_controllers STATIC)

qt_add_qml_module(miaopic_controllers
    URI MiaoPic
    VERSION 1.0
    RESOURCE_PREFIX "/qt/qml"
    OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/MiaoPic"
    DEPENDENCIES
        QtQuick
    SOURCES
        src/app/AppCoordinator.h
        src/app/AppCoordinator.cpp
        src/layout/MasonrySourceBase.h
        src/platform/HdrDisplayMonitor.h
        src/platform/HdrDisplayMonitor.cpp
        src/controllers/ControllerCommon.h
        src/controllers/AppShellController.h
        src/controllers/AppShellController.cpp
        src/controllers/ColorController.h
        src/controllers/ColorController.cpp
        src/controllers/EngineController.h
        src/controllers/EngineController.cpp
        src/controllers/LibraryController.h
        src/controllers/LibraryController.cpp
        src/controllers/LibraryControllerOps.cpp
        src/controllers/LibraryControllerFilters.cpp
        src/controllers/ImportController.h
        src/controllers/ImportController.cpp
        src/controllers/ImportClipboard.cpp
        src/controllers/OrganizeController.h
        src/controllers/OrganizeController.cpp
        src/controllers/OrganizeControllerOps.cpp
        src/controllers/SearchController.h
        src/controllers/SearchController.cpp
        src/controllers/TransferController.h
        src/controllers/TransferController.cpp
        src/controllers/BoardController.h
        src/controllers/BoardController.cpp
        src/controllers/BoardControllerOps.cpp
        src/controllers/BoardControllerGeo.cpp
        src/controllers/BoardControllerStyle.cpp
        src/controllers/BoardControllerActions.cpp
        src/controllers/BoardControllerExport.cpp
        src/controllers/BoardExportHelper.h
        src/controllers/BoardExportHelper.cpp
        src/controllers/PluginController.h
        src/controllers/PluginController.cpp
        src/controllers/PluginControllerOps.cpp
        src/controllers/PluginControllerImport.cpp
        src/controllers/AiMcpController.h
        src/controllers/AiMcpController.cpp
        src/controllers/AiMcpControllerM2.cpp
        src/controllers/AiMcpControllerM3.cpp
        src/controllers/AiMcpControllerE1.cpp
        src/controllers/AiMcpControllerE2.cpp
        src/controllers/AiMcpControllerE3.cpp
        src/controllers/AiMcpControllerE4.cpp
        src/controllers/SyncLanNotifier.h
        src/controllers/SyncLanNotifier.cpp
        src/controllers/SyncController.h
        src/controllers/SyncController.cpp
        src/controllers/SyncControllerOps.cpp
        src/controllers/AssetContextController.h
        src/controllers/AssetContextController.cpp
        src/controllers/AssetContextControllerOps.cpp
        src/controllers/StudioController.h
        src/controllers/StudioController.cpp
        src/controllers/UpdateController.h
        src/controllers/UpdateController.cpp
        src/controllers/MediaLabController.h
        src/controllers/MediaLabController.cpp
        src/items/MasonryViewportItem.h
        src/items/MasonryViewportItem.cpp
        src/items/MasonryViewportSelection.cpp
        src/items/MasonryViewportTransition.cpp
        src/items/MasonryThumbItem.h
        src/items/MasonryThumbItem.cpp
        src/items/BoardCanvasItem.h
        src/items/BoardCanvasItem.cpp
        src/items/HdrImageItem.h
        src/items/HdrImageItem.cpp
        src/items/TiledImageItem.h
        src/items/TiledImageItem.cpp
        src/items/AnimatedImageItem.h
        src/items/AnimatedImageItem.cpp
    QML_FILES
        qml/Main.qml
        qml/theme/Theme.qml
        qml/theme/ShortcutRegistry.qml
        qml/theme/SolidIconCatalog.qml
        ${_qml_components}
        ${_qml_panels}
        ${_qml_views}
)

# 编译 GLSL 440 着色器为跨平台 .qsb（开启 BATCHABLE 供 Qt 6 Scene Graph 合批渲染）
qt_add_shaders(miaopic_controllers "miaopic_sg_shaders"
    BATCHABLE
    PREFIX "/qt/qml/MiaoPic"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}"
    FILES
        shaders/hdr_image.vert
        shaders/hdr_image.frag
        shaders/board_bg.vert
        shaders/board_bg.frag
        shaders/tex_grayscale.vert
        shaders/tex_grayscale.frag
        shaders/rounded_clip.vert
        shaders/rounded_clip.frag
)

# 编译 QML ShaderEffect 专用严格蒙版、图标着色与玻璃高光着色器
qt_add_shaders(miaopic_controllers "miaopic_effect_shaders"
    PREFIX "/qt/qml/MiaoPic"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}"
    FILES
        shaders/icon_tint.vert
        shaders/icon_tint.frag
        shaders/icon_color.frag
        shaders/folder_backplate.frag
        shaders/folder_glass_front.frag
        shaders/folder_sheet.frag
        shaders/glass_shadow.frag
        shaders/glass_rim.frag
        shaders/glass_acrylic.frag
        shaders/checker_bg.frag
)

# 嵌入多分辨率应用图标（miao.png），供左上角标题栏、任务栏与 Alt+Tab 高分无损显示
qt_add_resources(miaopic_controllers "miaopic_app_icons"
    PREFIX "/qt/qml/MiaoPic"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/resources"
    FILES
        resources/icons/app-icon-16.png
        resources/icons/app-icon-24.png
        resources/icons/app-icon-32.png
        resources/icons/app-icon-48.png
        resources/icons/app-icon-64.png
        resources/icons/app-icon-128.png
        resources/icons/app-icon-256.png
)

target_include_directories(miaopic_controllers PUBLIC
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/app"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/controllers"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/items"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/platform"
)

target_link_libraries(miaopic_controllers PUBLIC
    Qt6::Core
    Qt6::Gui
    Qt6::Network
    Qt6::Qml
    Qt6::Quick
    Qt6::QuickControls2
    Qt6::QuickDialogs2
    miaopic_providers
)

if(MSVC)
    target_compile_options(miaopic_controllers PRIVATE /W4 /utf-8)
else()
    target_compile_options(miaopic_controllers PRIVATE -Wall -Wextra)
endif()

# ---- Qt 6 Quick 桌面主程序 ----
set(_miaopic_app_sources
    src/main.cpp
)
if(WIN32)
    list(APPEND _miaopic_app_sources resources/miaopic.rc)
endif()

qt_add_executable(MiaoPic
    ${_miaopic_app_sources}
)

target_link_libraries(MiaoPic PRIVATE
    miaopic_controllers
    miaopic_controllersplugin
)

if(MSVC)
    target_compile_options(MiaoPic PRIVATE /W4 /utf-8)
else()
    target_compile_options(MiaoPic PRIVATE -Wall -Wextra)
endif()

set_target_properties(MiaoPic PROPERTIES
    WIN32_EXECUTABLE TRUE
)

# ---- 界面译文 ----
# i18n/MiaoPic_<代码>.ts 是各语言的译文（入库，人工维护）；构建时由 lrelease 编译成 .qm 并作为资源嵌入
# miaopic_controllers 静态库（:/i18n/MiaoPic_<代码>.qm）。主程序、烟测和截图工具都链接这个库，
# 所以都带着全部译文，也不产生需要随包部署的额外文件。语言清单见上方 MIAOPIC_UI_LANGUAGES。
# 源码里增删文案后运行 `cmake --build <构建目录> --target update_translations`，
# lupdate 会扫描下列目标的 C++ 与 QML 源码并更新 .ts。
qt_add_translations(TARGETS miaopic_controllers
    SOURCE_TARGETS miaopic_bridge miaopic_providers miaopic_controllers MiaoPic
    TS_FILE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/i18n"
    RESOURCE_PREFIX "/i18n"
    NO_GENERATE_PLURALS_TS_FILE
    LUPDATE_OPTIONS -no-obsolete -locations relative
)

# ---- macOS：主程序做成 MiaoPic.app ----
# 非 Windows 平台可执行文件没有后缀，裸文件 `MiaoPic` 会与上面 QML 模块的输出目录
# `${CMAKE_CURRENT_BINARY_DIR}/MiaoPic` 同名，链接器写不进去（ld: Is a directory）。
# 做成 .app 后产物落在 MiaoPic.app/Contents/MacOS/MiaoPic，既消除冲突，也是出安装包的前提。
if(APPLE)
    set(MIAOPIC_MACOS_BUNDLE_ID "io.github.llleihh.miaopic" CACHE STRING
        "macOS 应用标识（CFBundleIdentifier），签名与公证前按发行主体确认")
    # 应用图标。Assets.car 是 Icon Composer 分层图标：macOS 26 起由系统实时渲染玻璃高光、
    # 层间投影和深色外观；MiaoPic.icns 留给不认分层图标的旧系统。
    # 两者由 scripts/make-macos-icon.py 从 assets/icons/MiaoPic.icon 编译后入库，构建期只拷贝，
    # 因此日常构建不依赖完整的 Xcode。
    set(MIAOPIC_MACOS_ICON_NAME "MiaoPic")
    set(_miaopic_macos_resources
        "${CMAKE_CURRENT_SOURCE_DIR}/resources/macos/Assets.car"
        "${CMAKE_CURRENT_SOURCE_DIR}/resources/macos/${MIAOPIC_MACOS_ICON_NAME}.icns"
    )
    target_sources(MiaoPic PRIVATE ${_miaopic_macos_resources})
    set_source_files_properties(${_miaopic_macos_resources} PROPERTIES
        MACOSX_PACKAGE_LOCATION "Resources")

    set_target_properties(MiaoPic PROPERTIES
        MACOSX_BUNDLE TRUE
        MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/resources/macos/Info.plist.in"
        MACOSX_BUNDLE_BUNDLE_NAME "MiaoPic"
        MACOSX_BUNDLE_GUI_IDENTIFIER "${MIAOPIC_MACOS_BUNDLE_ID}"
        MACOSX_BUNDLE_BUNDLE_VERSION "${PROJECT_VERSION}"
        MACOSX_BUNDLE_SHORT_VERSION_STRING "${PROJECT_VERSION}"
        MACOSX_BUNDLE_ICON_FILE "${MIAOPIC_MACOS_ICON_NAME}"
        MACOSX_BUNDLE_COPYRIGHT "Copyright © MiaoPic Contributors. Licensed under GPL-3.0."
    )

    # 主程序按 applicationDirPath() 查找伴生可执行文件，在 .app 里即 Contents/MacOS，
    # 所以 MCP 桥与本地 AI worker 要同步进包内，而不是留在构建目录。
    add_custom_target(miaopic_stage_bundle_runtime ALL
        COMMAND "${CMAKE_COMMAND}" -E make_directory "$<TARGET_BUNDLE_CONTENT_DIR:MiaoPic>/MacOS"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different
            "${MIAOPIC_MCP_BRIDGE}"
            "${MIAOPIC_AI_WORKER}"
            "$<TARGET_BUNDLE_CONTENT_DIR:MiaoPic>/MacOS"
        COMMENT "Staging miaopic-mcp and miaopic-ai-worker into MiaoPic.app/Contents/MacOS"
    )
    add_dependencies(miaopic_stage_bundle_runtime miaopic_ffi_build)
endif()

# 自动部署 Qt 运行时（发布态）或在开发态生成 qt.conf 指向本地 Qt SDK 插件/QML 路径
if(WIN32)
    get_target_property(_qt_qmake_location Qt6::qmake IMPORTED_LOCATION)
    get_filename_component(_qt_bin_dir "${_qt_qmake_location}" DIRECTORY)
    get_filename_component(_qt_prefix_dir "${_qt_bin_dir}" DIRECTORY)

    if(MIAOPIC_DEPLOY_QT)
        find_program(WINDEPLOYQT_EXECUTABLE windeployqt HINTS "${_qt_bin_dir}")
        if(WINDEPLOYQT_EXECUTABLE)
            add_custom_command(TARGET MiaoPic POST_BUILD
                COMMAND "${WINDEPLOYQT_EXECUTABLE}"
                    "$<IF:$<CONFIG:Debug>,--debug,--release>"
                    --no-translations
                    --no-opengl-sw
                    --no-compiler-runtime
                    --qmldir "${CMAKE_CURRENT_SOURCE_DIR}/qml"
                    "$<TARGET_FILE:MiaoPic>"
                COMMENT "Deploying Qt 6 Quick runtime with windeployqt"
            )
        endif()
    else()
        file(GENERATE
            OUTPUT "$<TARGET_FILE_DIR:MiaoPic>/qt.conf"
            CONTENT "[Paths]\nPrefix = ${_qt_prefix_dir}\n"
        )
    endif()
endif()

# ---- C++ / FFI 集成单元测试、压测与独立 UI 烟测 ----
if(MIAOPIC_BUILD_TESTS)
    get_target_property(_qt_qmake_location Qt6::qmake IMPORTED_LOCATION)
    get_filename_component(_qt_bin_dir "${_qt_qmake_location}" DIRECTORY)

    function(miaopic_add_unit_test target_name source_file)
        qt_add_executable(${target_name} "${source_file}")
        target_link_libraries(${target_name} PRIVATE Qt6::Test ${ARGN})
        if(MSVC)
            target_compile_options(${target_name} PRIVATE /W4 /utf-8)
        else()
            target_compile_options(${target_name} PRIVATE -Wall -Wextra)
        endif()
        add_test(NAME ${target_name} COMMAND ${target_name})
    endfunction()

    miaopic_add_unit_test(BridgeTest tests/BridgeTest.cpp miaopic_controllers)
    miaopic_add_unit_test(MediaProviderTest tests/MediaProviderTest.cpp miaopic_providers)
    miaopic_add_unit_test(LayoutBenchmarkTest tests/LayoutBenchmarkTest.cpp miaopic_bridge)
    miaopic_add_unit_test(AppShellTest tests/AppShellTest.cpp miaopic_controllers)
    miaopic_add_unit_test(LibraryImportTest tests/LibraryImportTest.cpp miaopic_controllers)
    miaopic_add_unit_test(OrganizeTest tests/OrganizeTest.cpp miaopic_controllers)
    miaopic_add_unit_test(SearchSmartFolderTest tests/SearchSmartFolderTest.cpp miaopic_controllers)
    miaopic_add_unit_test(LightboxTransferTest tests/LightboxTransferTest.cpp miaopic_controllers)
    miaopic_add_unit_test(BoardTest tests/BoardTest.cpp miaopic_controllers)
    miaopic_add_unit_test(PluginTest tests/PluginTest.cpp miaopic_controllers)
    miaopic_add_unit_test(SyncLibraryTest tests/SyncLibraryTest.cpp miaopic_controllers)
    miaopic_add_unit_test(AssetContextTest tests/AssetContextTest.cpp miaopic_controllers)
    miaopic_add_unit_test(UiLanguageTest tests/UiLanguageTest.cpp miaopic_providers)

    # 独立端到端 UI 烟测二进制（已彻底剥离出生产版 MiaoPic.exe）
    qt_add_executable(MiaoPicSmokeTest tests/SmokeTest.cpp)
    target_link_libraries(MiaoPicSmokeTest PRIVATE
        miaopic_controllers
        miaopic_controllersplugin
        Qt6::Test
    )
    if(MSVC)
        target_compile_options(MiaoPicSmokeTest PRIVATE /W4 /utf-8)
    else()
        target_compile_options(MiaoPicSmokeTest PRIVATE -Wall -Wextra)
    endif()
    add_test(NAME MiaoPicSmokeTest COMMAND MiaoPicSmokeTest)

    # 界面截图工具（不是自动化测试，不注册到 ctest）：导出指定语言下主要页面的画面，
    # 新增或修改译文后用它人工检查有没有溢出、截断或漏译。用法见 tests/I18nScreenshots.cpp 文件头。
    qt_add_executable(MiaoPicI18nShots tests/I18nScreenshots.cpp)
    target_link_libraries(MiaoPicI18nShots PRIVATE
        miaopic_controllers
        miaopic_controllersplugin
    )
    if(MSVC)
        target_compile_options(MiaoPicI18nShots PRIVATE /W4 /utf-8)
    else()
        target_compile_options(MiaoPicI18nShots PRIVATE -Wall -Wextra)
    endif()

    if(WIN32)
        set_tests_properties(BridgeTest LayoutBenchmarkTest PROPERTIES
            ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:${_qt_bin_dir}"
        )
        set_tests_properties(
            MediaProviderTest AppShellTest LibraryImportTest OrganizeTest
            SearchSmartFolderTest LightboxTransferTest BoardTest PluginTest
            SyncLibraryTest AssetContextTest MiaoPicSmokeTest
            PROPERTIES
                ENVIRONMENT "QT_QPA_PLATFORM=offscreen"
                ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:${_qt_bin_dir}"
        )
    endif()
endif()
