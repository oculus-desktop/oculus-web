subdir('web-process-extension')

libephyembed_sources = [
  'ephy-about-handler.vala',
  'ephy-client-certificate-manager.vala',
  'ephy-downloads-manager.vala',
  'ephy-download.vala',
  'ephy-embed.vala',
  'ephy-embed-autofill.vala',
  'ephy-embed-container.vala',
  'ephy-embed-defines.vala',
  'ephy-embed-prefs.vala',
  'ephy-embed-shell.vala',
  'ephy-embed-utils.vala',
  'ephy-encoding.vala',
  'ephy-encodings.vala',
  'ephy-file-monitor.vala',
  'ephy-filters-manager.vala',
  'ephy-find-toolbar.vala',
  'ephy-floating-bar.vala',
  'ephy-message-dialog.vala',
  'ephy-passkeys.vala',
  'ephy-password-sync-offer.vala',
  'ephy-password-popover.vala',
  'ephy-reader-handler.vala',
  'ephy-search-entry.vala',
  'ephy-view-source-handler.vala',
  'ephy-web-view.vala'
]

libephyembed_deps = [
  config_h,
  ephyautofill_dep,
  ephymisc_dep,
  gck_dep,
  gcr_dep,
  gio_dep,
  glib_dep,
  granite_dep,
  gtk_dep,
  gtk_wayland_dep,
  libadwaita_dep,
  libsecret_dep,
  libsoup_dep,
  m_dep,
  pwquality_dep,
  webkitgtk_dep
]

libephyembed_includes = include_directories(
  '.',
  '..',
  '../lib',
  '../lib/autofill',
  '../lib/contrib',
  '../lib/history',
  '../lib/passwords',
)

libephyembed = static_library('ephyembed',
  libephyembed_sources,
  dependencies: libephyembed_deps,
  include_directories: libephyembed_includes,
  c_args: vala_c_args + ['-DGCK_API_SUBJECT_TO_CHANGE', '-DGCR_API_SUBJECT_TO_CHANGE'],
  vala_args: vala_args + ['--pkg=posix', '--pkg=ephy-embed-c'],
  vala_header: 'ephy-embed-vala.h',
  vala_vapi: 'ephy-embed.vapi',
)

ephyembed_dep = declare_dependency(
  link_with: libephyembed,
  include_directories: libephyembed_includes,
  dependencies: libephyembed_deps
)
