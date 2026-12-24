# Oculus: the browser's own icon at every size, and elementary's symbolic status icons that Epiphany's elementary
# stylesheet and patches use. Both came from elementary/browser, which the old Oculus Web Flatpak installed.
foreach size : ['16', '24', '32', '48', '64', '128']
  foreach scale : ['', '@2']
    install_data(
      'icons' / size + '.svg',
      install_dir: datadir / 'icons' / 'hicolor' / size + 'x' + size + scale / 'apps',
      rename: application_id + '.svg'
    )
  endforeach
endforeach

foreach icon : run_command('sh', '-c', 'cd "$1" && ls status', 'sh', meson.current_source_dir(), check: true).stdout().split()
  install_data('status' / icon, install_dir: datadir / 'icons' / 'elementary' / 'status' / 'symbolic')
endforeach

# The first-start migration from GNOME Web (ADR 0040). Vala, as our own code is. Started by src/ephy-main.c.
add_languages('vala', required: true)
migrate = executable('oculus-web-migrate',
  'migrate.vala',
  dependencies: [dependency('glib-2.0'), dependency('gio-2.0')],
  install: true,
  install_dir: pkglibexecdir
)

# Ask about this page (ADR 0040): the side pane is Vala (ask.vala). valac makes C and a header from it here, and
# src/meson.build compiles the C into libephymain, so that the window's C can use the header. It uses Marble.
marble_dep = dependency('marble-9')
oculus_ask = custom_target('oculus-ask',
  input: ['ask.vala', 'shots.vala'],
  output: ['ask.c', 'shots.c', 'oculus-ask.h'],
  command: [find_program('valac'), '-C', '--pkg', 'gtk4', '--pkg', 'json-glib-1.0', '--pkg', 'marble-core-1', '--pkg', 'marble-9', '--pkg', 'libadwaita-1', '--pkg', 'WebKit-6.0', '--pkg', 'JavaScriptCore-6.0', '--target-glib', '2.84',
            '--directory', '@OUTDIR@', '--header', '@OUTDIR@/oculus-ask.h', '@INPUT@']
)

test('oculus-web-migrate', find_program('migrate-test.sh'), args: [migrate])

# Every model action is a Marble tool (ADR 0041): Marble's lint finds app code that reacts to model output on its own. It reads the
# Vala (oculus/) and the C of the browser (src/), which has no Ask code of its own.
no_app_actions = find_program('check-no-app-actions', required: false)
if no_app_actions.found()
  test('no-app-actions', no_app_actions, args: [meson.project_source_root() / 'oculus', meson.project_source_root() / 'src'],
    workdir: meson.project_source_root())
endif
