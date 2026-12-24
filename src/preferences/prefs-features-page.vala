/* -*- Mode: C; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */

/* The page of WebKit's features, prefs-features-page.blp */
public class PrefsFeaturesPage : Adw.PreferencesPage {
    private unowned Adw.ButtonRow reset_all_row;
    private int non_default_values;

    public unowned Ephy.PrefsDialog dialog { get; construct set; }
    public Ephy.AdaptiveMode adaptive_mode { get; set; default = Ephy.AdaptiveMode.NORMAL; }

    class construct {
        set_template_from_resource ("/com/oculusdesktop/web/gtk/prefs-features-page.ui");
        bind_template_child_full ("reset_all_row", false, 0);

        bind_template_callback_full ("reset_all_row_activated_cb", (GLib.Callback) reset_all_row_activated_cb);
    }

    construct {
        var groups = new GLib.GenericArray<Adw.PreferencesGroup> (10);
        var feature_list = PrefsC.settings_get_all_features ();
        unowned WebKit.Settings settings = Ephy.embed_prefs_get_settings ();
        bool show_internal = Ephy.settings_get (Prefs.EPHY_PREFS_UI_SCHEMA).get_boolean (Prefs.EPHY_PREFS_UI_WEBKIT_INTERNAL_FEATURES);

        init_template ();

        reset_all_row = (Adw.ButtonRow) get_template_child (typeof (PrefsFeaturesPage), "reset_all_row");

        for (size_t i = 0; i < feature_list.get_length (); i++) {
            unowned PrefsC.Feature feature = feature_list.get (i);
            PrefsC.FeatureStatus status = feature.get_status ();

            if (status != PrefsC.FeatureStatus.EMBEDDER && (show_internal || status != PrefsC.FeatureStatus.INTERNAL)) {
                unowned Adw.PreferencesGroup group = get_or_create_group (groups, feature.get_category ());
                group.add (create_row (settings, feature));
            }
        }

        groups.sort_with_data ((a, b) => GLib.strcmp (a.get_title (), b.get_title ()));

        for (uint i = 0; i < groups.length; i++)
            add (groups[i]);

        var breakpoint = new Adw.Breakpoint (Adw.BreakpointCondition.parse ("max-width: 600px"));
        breakpoint.add_setter (this, "adaptive-mode", Ephy.AdaptiveMode.NARROW);

        dialog.add_breakpoint (breakpoint);
    }

    private static unowned Adw.PreferencesGroup get_or_create_group (GLib.GenericArray<Adw.PreferencesGroup> groups, string title) {
        for (uint i = 0; i < groups.length; i++) {
            if (title == groups[i].get_title ())
                return groups[i];
        }

        var group = new Adw.PreferencesGroup ();
        group.set_title (title);
        groups.add (group);
        return groups[groups.length - 1];
    }

    private static unowned string status_nick (PrefsC.Feature feature) {
        var status_enum = (GLib.EnumClass) typeof (PrefsC.FeatureStatus).class_ref ();
        return status_enum.get_value (feature.get_status ()).value_nick;
    }

    private Adw.ActionRow create_row (WebKit.Settings settings, PrefsC.Feature feature) {
        var row = new Adw.ActionRow ();
        var switch_widget = new Gtk.Switch ();
        var reset = new Gtk.Button.from_icon_name ("edit-undo-symbolic");
        var label = new Gtk.Label (status_nick (feature));
        bool enabled = PrefsC.settings_get_feature_enabled (settings, feature);

        row.set_use_markup (false);
        row.set_title (feature.get_name ());

        bind_to_adaptive_mode (this, label, row, feature);

        row.set_data<unowned PrefsC.Feature> ("feature", feature);

        switch_widget.set_valign (Gtk.Align.CENTER);
        switch_widget.set_active (enabled);
        reset.set_sensitive (enabled != feature.get_default_value ());

        reset.set_tooltip_text (_("Reset to default"));
        reset.set_valign (Gtk.Align.CENTER);
        reset.add_css_class ("flat");

        label.set_use_markup (false);
        label.add_css_class ("dim-label");
        label.add_css_class ("caption");

        connect_reset (reset, feature);
        connect_switch (switch_widget, reset);

        row.add_suffix (label);
        row.add_suffix (switch_widget);
        row.add_suffix (reset);
        row.set_activatable_widget (switch_widget);

        return row;
    }

    // Static, so that the bindings and handlers do not keep references on the page
    private static void bind_to_adaptive_mode (PrefsFeaturesPage self, Gtk.Label label, Adw.ActionRow row, PrefsC.Feature feature) {
        self.bind_property ("adaptive-mode", label, "visible", GLib.BindingFlags.SYNC_CREATE, (binding, from_value, ref to_value) => {
            to_value.set_boolean (from_value.get_enum () != Ephy.AdaptiveMode.NARROW);
            return true;
        });

        self.bind_property ("adaptive-mode", row, "subtitle", GLib.BindingFlags.SYNC_CREATE, (binding, from_value, ref to_value) => {
            unowned string? description = from_value.get_enum () == Ephy.AdaptiveMode.NARROW
                                          ? status_nick (feature)
                                          : feature.get_details ();

            if (description == null)
                return false;

            to_value.set_string (description);
            return true;
        });
    }

    // Apart, so that the button's own handler does not keep a reference on the button
    private static void connect_reset (Gtk.Button reset, PrefsC.Feature feature) {
        reset.clicked.connect ((button) => {
            feature_switch_reset (button, feature);
        });
    }

    private static void connect_switch (Gtk.Switch switch_widget, Gtk.Button reset) {
        switch_widget.notify["active"].connect ((object, pspec) => {
            feature_switch_notify_active ((Gtk.Switch) object, reset);
        });
    }

    private static void feature_switch_notify_active (Gtk.Switch switch_widget, Gtk.Button reset_button) {
        bool enabled = switch_widget.get_active ();
        unowned Gtk.Widget row = reset_button.get_ancestor (typeof (Adw.ActionRow));
        unowned PrefsC.Feature feature = row.get_data<unowned PrefsC.Feature> ("feature");
        bool is_default = enabled == feature.get_default_value ();
        unowned WebKit.Settings settings = Ephy.embed_prefs_get_settings ();

        if (enabled != PrefsC.settings_get_feature_enabled (settings, feature)) {
            unowned PrefsFeaturesPage self = (PrefsFeaturesPage) reset_button.get_ancestor (typeof (PrefsFeaturesPage));

            PrefsC.settings_set_feature_enabled (settings, feature, enabled);
            reset_button.set_sensitive (!is_default);

            if (is_default && self.non_default_values != 0)
                self.non_default_values--;
            else if (!is_default)
                self.non_default_values++;
            self.reset_all_row.set_sensitive (self.non_default_values != 0);
        }
    }

    private static void feature_switch_reset (Gtk.Button button, PrefsC.Feature feature) {
        unowned WebKit.Settings settings = Ephy.embed_prefs_get_settings ();
        bool enabled = feature.get_default_value ();

        if (enabled != PrefsC.settings_get_feature_enabled (settings, feature)) {
            unowned Adw.ActionRow parent = (Adw.ActionRow) button.get_ancestor (typeof (Adw.ActionRow));
            unowned PrefsFeaturesPage self = (PrefsFeaturesPage) button.get_ancestor (typeof (PrefsFeaturesPage));

            unowned Gtk.Switch switch_widget = (Gtk.Switch) parent.get_activatable_widget ();
            PrefsC.settings_set_feature_enabled (settings, feature, enabled);
            switch_widget.set_active (enabled);
            button.set_sensitive (!enabled);
            self.non_default_values--;
            self.reset_all_row.set_sensitive (self.non_default_values != 0);
        }
    }

    private static unowned Gtk.Button row_reset_button (Gtk.Widget row) {
        return (Gtk.Button) row.get_first_child ().get_last_child ().get_last_child ();
    }

    private void reset_all_toast_button_clicked_cb () {
        unowned WebKit.Settings settings = Ephy.embed_prefs_get_settings ();
        unowned Adw.PreferencesGroup? group;
        uint i = 1;

        while ((group = get_group (i++)) != null) {
            unowned Gtk.Widget? row;
            uint j = 0;

            while ((row = group.get_row (j++)) != null) {
                unowned Gtk.Switch switch_widget = (Gtk.Switch) ((Adw.ActionRow) row).get_activatable_widget ();
                unowned Gtk.Button button = row_reset_button (row);
                unowned PrefsC.Feature feature = row.get_data<unowned PrefsC.Feature> ("feature");
                unowned string? prev_value = row.steal_data<unowned string> ("prev-value");

                if (prev_value == null)
                    continue;

                bool enabled = prev_value == "active";
                PrefsC.settings_set_feature_enabled (settings, feature, enabled);
                switch_widget.set_active (enabled);
                button.set_sensitive (true);
                non_default_values++;
            }
        }

        reset_all_row.set_sensitive (true);
    }

    private static void reset_all_row_activated_cb (Adw.ButtonRow reset_row, PrefsFeaturesPage self) {
        unowned WebKit.Settings settings = Ephy.embed_prefs_get_settings ();
        unowned Adw.PreferencesGroup? group;
        uint i = 1;

        while ((group = self.get_group (i++)) != null) {
            unowned Gtk.Widget? row;
            uint j = 0;

            while ((row = group.get_row (j++)) != null) {
                unowned Gtk.Switch switch_widget = (Gtk.Switch) ((Adw.ActionRow) row).get_activatable_widget ();
                unowned Gtk.Button button = row_reset_button (row);
                unowned PrefsC.Feature feature = row.get_data<unowned PrefsC.Feature> ("feature");
                bool active = switch_widget.get_active ();
                bool enabled = feature.get_default_value ();

                if (active == enabled)
                    continue;

                row.set_data<unowned string> ("prev-value", active ? "active" : "inactive");

                PrefsC.settings_set_feature_enabled (settings, feature, enabled);
                switch_widget.set_active (enabled);
                button.set_sensitive (false);
            }
        }

        self.non_default_values = 0;
        self.reset_all_row.set_sensitive (false);

        var toast = new Adw.Toast (_("All values reset"));
        toast.set_button_label (_("_Undo"));
        toast.button_clicked.connect (self.reset_all_toast_button_clicked_cb);
        self.dialog.add_toast (toast);
    }
}
