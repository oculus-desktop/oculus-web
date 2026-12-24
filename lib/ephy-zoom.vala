/*
 *  Copyright © 2003 Christian Persch
 *
 *  This file is part of Epiphany. GPL-3.0-or-later.
 */

namespace Ephy {
    private const float zoom_steps[14] = {
        0.30f, 0.50f, 0.67f, 0.80f, 0.90f, 1.00f, 1.10f, 1.20f, 1.33f, 1.50f, 1.70f, 2.00f, 2.40f, 3.00f
    };

    public float zoom_get_changed_zoom_level (float level, int steps) {
        int n = zoom_steps.length;
        int i;

        for (i = 0; i < n; i++) {
            if (zoom_steps[i] == level)
                break;
        }

        if (i == n) {
            /* No exact step found, try to find the nearest value */
            for (i = 0; i < n - 1; i++) {
                if (zoom_steps[i] < level && zoom_steps[i + 1] > level)
                    break;
            }
        }

        if (i == n) {
            /* Still no match? Return default */
            return (float) settings_get (Prefs.EPHY_PREFS_WEB_SCHEMA).get_double (Prefs.EPHY_PREFS_WEB_DEFAULT_ZOOM_LEVEL);
        }

        if (steps == -1 && i > 0)
            return zoom_steps[i - 1];
        if (steps == 1 && i < n - 1)
            return zoom_steps[i + 1];

        /* Ensure that we have a consistent value */
        return level;
    }

    public int zoom_get_index (double value) {
        for (int idx = 0; idx < zoom_steps.length; idx++) {
            if (zoom_steps[idx] == value)
                return idx;
        }

        return 5;
    }

    public double zoom_get_value (int index) {
        if (index < 0 || index >= zoom_steps.length)
            return 100;

        return zoom_steps[index];
    }
}
