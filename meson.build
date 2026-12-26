project('oculus-web', 'c', 'vala',
  license: 'GPL3+',
  version: '27.0',
  meson_version: '>= 1.1',
  default_options: ['c_std=gnu23',
                    'warning_level=2']
)

gnome = import('gnome')
i18n = import('i18n')

prefix = get_option('prefix')
datadir = join_paths(prefix, get_option('datadir'))
desktopdir = join_paths(datadir, 'applications')
libdir = join_paths(prefix, get_option('libdir'))
libexecdir = join_paths(prefix, get_option('libexecdir'))
liblocaledir = join_paths(prefix, libdir, 'locale')
localedir = join_paths(prefix, get_option('localedir'))
pkgdatadir = join_paths(datadir, 'oculus-web')
pkglibdir = join_paths(libdir, 'oculus-web')
pkglibexecdir = join_paths(libexecdir, 'oculus-web')
servicedir = join_paths(datadir, 'dbus-1', 'services')
webprocessextensionsdir = join_paths(pkglibdir, 'web-process-extensions')

iso_codes = dependency('iso-codes')
iso_codes_prefix = iso_codes.get_variable(pkgconfig: 'prefix')

profile = get_option('profile')
application_id = 'com.oculusdesktop.web'

if profile != ''
  application_id = 'com.oculusdesktop.web.' + profile
endif

conf = configuration_data()
conf.set_quoted('APPLICATION_ID', application_id)
conf.set_quoted('BUILD_ROOT', meson.project_build_root())
conf.set_quoted('EPHY_WEB_APP_GAPPLICATION_ID_PREFIX', application_id + '.WebApp_')
developer_mode = get_option('developer_mode')
conf.set10('DEVELOPER_MODE', developer_mode)
conf.set_quoted('EPHY_WEB_PROCESS_EXTENSIONS_DIR', webprocessextensionsdir)
conf.set_quoted('GETTEXT_PACKAGE', meson.project_name())
conf.set_quoted('ISO_CODES_PREFIX', iso_codes_prefix)
conf.set_quoted('LIBLOCALEDIR', liblocaledir)
conf.set_quoted('LOCALEDIR', localedir)
conf.set_quoted('PKGLIBEXECDIR', pkglibexecdir)
conf.set_quoted('PROFILE', profile)
conf.set_quoted('SOURCE_ROOT', meson.project_source_root())
tech_preview = get_option('tech_preview')
conf.set10('TECH_PREVIEW', tech_preview)
conf.set10('CANARY', profile == 'Canary')
conf.set_quoted('G_LOG_DOMAIN', 'oculus-web')

version_array = meson.project_version().split('.')
conf.set('EPHY_MAJOR_VERSION', version_array[0].to_int())
if version_array[1] in ['alpha', 'beta', 'rc']
  conf.set('EPHY_MINOR_VERSION', 0)
else
  conf.set('EPHY_MINOR_VERSION', version_array[1].to_int())
endif
conf.set('EPHY_MICRO_VERSION', 0)

conf.set_quoted('EPHY_VERSION', meson.project_version())
conf.set_quoted('VERSION', meson.project_version())

glib_requirement = '>= 2.84.0'
gtk_requirement = '>= 4.21.0'
libadwaita_requirement = '>= 1.8.alpha'
nettle_requirement = '>= 3.4'
webkitgtk_requirement = '>= 2.53.90'

conf.set('GLIB_VERSION_MIN_REQUIRED', 'GLIB_VERSION_2_84')
conf.set('GLIB_VERSION_MAX_ALLOWED', 'GLIB_VERSION_2_84')
conf.set('GDK_VERSION_MIN_REQUIRED', 'GDK_VERSION_4_22')
conf.set('GDK_VERSION_MAX_ALLOWED', 'GDK_VERSION_4_22')
conf.set('ADW_VERSION_MIN_REQUIRED', 'ADW_VERSION_1_8')
conf.set('ADW_VERSION_MAX_ALLOWED', 'ADW_VERSION_1_8')

cairo_dep = dependency('cairo', version: '>= 1.2')
gck_dep = dependency('gck-2')
gcr_dep = dependency('gcr-4', version: '>= 3.9.0')
gdk_pixbuf_dep = dependency('gdk-pixbuf-2.0', version: '>= 2.36.5')
gio_dep = dependency('gio-2.0', version: glib_requirement)
gio_unix_dep = dependency('gio-unix-2.0', version: glib_requirement)
glib_dep = dependency('glib-2.0', version: glib_requirement)
granite_dep = dependency('granite-9', version: '>= 9.0.0')
gsettings_desktop_schemas = dependency('gsettings-desktop-schemas')
gstreamer_dep = dependency('gstreamer-1.0')
gtk_dep = dependency('gtk4', version: gtk_requirement)
# The window handle that portal dialogs attach to
gtk_wayland_dep = dependency('gtk4-wayland')
gtk_unix_print_dep = dependency('gtk4-unix-print', version: gtk_requirement)
iso_codes_dep = dependency('iso-codes', version: '>= 0.35')
json_glib_dep = dependency('json-glib-1.0', version: '>= 1.6')
libadwaita_dep = dependency('libadwaita-1', version: libadwaita_requirement)
libsecret_dep = dependency('libsecret-1', version: '>= 0.19.0')
libsoup_dep = dependency('libsoup-3.0', version: '>= 2.99.4')
libxml_dep = dependency('libxml-2.0', version: '>= 2.6.12')
nettle_dep = dependency('nettle', version: nettle_requirement)
portal_dep = dependency('libportal-gtk4', version: '>= 0.6')
pwquality_dep = dependency('pwquality')
sqlite3_dep = dependency('sqlite3', version: '>= 3.22')
webkitgtk_dep = dependency('webkitgtk-6.0', version: webkitgtk_requirement)
webkitgtk_web_extension_dep = dependency('webkitgtk-web-process-extension-6.0', version: webkitgtk_requirement)

config_h = declare_dependency(
  sources: configure_file(
    output: 'config.h',
    configuration: conf
  )
)

cc = meson.get_compiler('c')

m_dep = cc.find_library('m', required: false)

cflags = cc.get_supported_arguments(['-Werror=implicit-function-declaration',
                                     '-Wno-cast-function-type',
                                     '-Wno-missing-field-initializers',
                                     '-Wno-unused-parameter'])
add_project_arguments(cflags,
                      language: 'c')

# Our bindings of C libraries are in vapi/. The C that valac writes does not include config.h itself
vala_args = [
  '--vapidir=' + meson.project_source_root() / 'vapi',
  '--target-glib=2.84',
  '--pkg=ephy-lib-c',
  '--pkg=ephy-jsc',
  '--pkg=ephy-signal',
  '--pkg=javascriptcoregtk-6.0'
]
# The C that valac writes is full of unused temporaries and drops const, which says nothing about the .vala files;
# valac reports unused variables and deprecations itself. Only Vala targets take these, not third-party/.
vala_c_args = ['-include', meson.project_build_root() / 'config.h'] + cc.get_supported_arguments([
  '-Wno-deprecated-declarations',
  '-Wno-discarded-qualifiers',
  '-Wno-pointer-sign',
  '-Wno-sign-compare',
  '-Wno-unused-but-set-variable',
  '-Wno-unused-function',
  '-Wno-unused-label',
  '-Wno-unused-value',
  '-Wno-unused-variable'
])

subdir('data')
subdir('oculus')
subdir('po')
subdir('third-party')
subdir('lib')
subdir('embed')
subdir('src')
subdir('tests')

gnome.post_install(
  gtk_update_icon_cache: true,
  glib_compile_schemas: true,
  update_desktop_database: true
)
