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

# The first-start migration from an earlier version or from GNOME Web (ADR 0040). Vala, as our own code is. Started by src/ephy-main.vala.
add_languages('vala', required: true)
migrate = executable('oculus-web-migrate',
  'migrate.vala',
  c_args: vala_c_args,
  dependencies: [dependency('glib-2.0'), dependency('gio-2.0')],
  install: true,
  install_dir: pkglibexecdir
)

# Ask about this page (ADR 0040): the side pane (ask.vala, shots.vala) is compiled into libephymain. It uses Marble.
marble_dep = dependency('marble-9')
ask_sources = files('ask.vala', 'shots.vala')

test('oculus-web-migrate', find_program('migrate-test.sh'), args: [migrate])

# Every model action is a Marble tool (ADR 0041): Marble's lint finds app code that reacts to model output on its own. It
# reads the Ask pane (oculus/) and the browser (src/), which has no Ask code of its own.
no_app_actions = find_program('check-no-app-actions', required: false)
if no_app_actions.found()
  test('no-app-actions', no_app_actions, args: [meson.project_source_root() / 'oculus', meson.project_source_root() / 'src'],
    workdir: meson.project_source_root())
endif
