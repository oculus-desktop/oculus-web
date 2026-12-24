/*
 *  Copyright © 2022 Igalia S.L.
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

/* Lookups that return null (or -1) instead of failing when a member is missing or of the wrong type. */

namespace Ephy {
    public unowned string? json_object_get_string (Json.Object object, string name) {
        return json_node_to_string (object.get_member (name));
    }

    public string? json_object_dup_string (Json.Object object, string name) {
        return json_object_get_string (object, name);
    }

    public int64 json_object_get_int (Json.Object object, string name) {
        return json_node_get_int (object.get_member (name));
    }

    public double json_object_get_double_with_default (Json.Object object, string name, double default_value) {
        unowned Json.Node? node = object.get_member (name);

        if (node == null || node.get_node_type () != Json.NodeType.VALUE)
            return default_value;

        if (node.get_value_type () == typeof (string))
            return default_value;

        return node.get_double ();
    }

    public double json_object_get_double (Json.Object object, string name) {
        return json_object_get_double_with_default (object, name, -1.0);
    }

    public unowned Json.Array? json_object_get_array (Json.Object object, string name) {
        unowned Json.Node? node = object.get_member (name);

        if (node == null || node.get_node_type () != Json.NodeType.ARRAY)
            return null;

        return node.get_array ();
    }

    public unowned Json.Object? json_object_get_object (Json.Object object, string name) {
        return json_node_get_object (object.get_member (name));
    }

    public bool json_object_get_boolean (Json.Object object, string name, bool default_value) {
        unowned Json.Node? node = object.get_member (name);

        if (node == null || node.get_node_type () != Json.NodeType.VALUE)
            return default_value;

        if (node.get_value_type () == typeof (string))
            return default_value;

        return node.get_boolean ();
    }

    public unowned Json.Object? json_node_get_object (Json.Node? node) {
        if (node == null || node.get_node_type () != Json.NodeType.OBJECT)
            return null;

        return node.get_object ();
    }

    public unowned string? json_node_to_string (Json.Node? node) {
        if (node == null || node.get_node_type () != Json.NodeType.VALUE)
            return null;

        if (node.get_value_type () != typeof (string))
            return null;

        return node.get_string ();
    }

    public int64 json_node_get_int (Json.Node? node) {
        if (node == null || node.get_node_type () != Json.NodeType.VALUE)
            return -1;

        if (node.get_value_type () == typeof (string))
            return -1;

        return node.get_int ();
    }

    public double json_node_get_double (Json.Node? node) {
        if (node == null || node.get_node_type () != Json.NodeType.VALUE)
            return -1.0;

        if (node.get_value_type () == typeof (string))
            return -1.0;

        return node.get_double ();
    }

    public unowned string? json_array_get_string_with_default (Json.Array array, uint index, string? default_value) {
        unowned string? value = json_node_to_string (json_array_get_element (array, index));
        if (value == null)
            return default_value;

        return value;
    }

    public unowned Json.Node? json_array_get_element (Json.Array array, uint index) {
        if (index >= array.get_length ())
            return null;

        return array.get_element (index);
    }

    public unowned string? json_array_get_string (Json.Array array, uint index) {
        return json_node_to_string (json_array_get_element (array, index));
    }

    public unowned Json.Object? json_array_get_object (Json.Array array, uint index) {
        return json_node_get_object (json_array_get_element (array, index));
    }

    public int64 json_array_get_int (Json.Array array, uint index) {
        return json_node_get_int (json_array_get_element (array, index));
    }

    public double json_array_get_double (Json.Array array, uint index) {
        return json_node_get_double (json_array_get_element (array, index));
    }

    /* A valid, maybe empty, array of strings. */
    public GLib.GenericArray<string> json_object_get_string_array (Json.Object object, string name) {
        unowned Json.Array? array = json_object_get_array (object, name);
        var strings = new GLib.GenericArray<string> ();

        if (array == null)
            return strings;

        for (uint i = 0; i < array.get_length (); i++) {
            unowned string? value = json_array_get_string (array, i);

            if (value == null)
                break;

            strings.add (value);
        }

        return strings;
    }
}
