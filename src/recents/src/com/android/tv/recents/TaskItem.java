/*
 * Copyright (C) 2026
 *
 * SPDX-License-Identifier: Apache-2.0
 */

package com.android.tv.recents;

import android.content.ComponentName;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.drawable.Drawable;

/** The small amount of task data the TV recents cards need. */
final class TaskItem {
    final int taskId;
    final CharSequence label;
    final Drawable icon;
    final Drawable banner;
    final Intent baseIntent;
    final ComponentName component;
    final boolean isHome;

    TaskItem(int taskId, CharSequence label, Drawable icon, Drawable banner,
            Intent baseIntent, ComponentName component, boolean isHome) {
        this.taskId = taskId;
        this.label = label;
        this.icon = icon;
        this.banner = banner;
        this.baseIntent = baseIntent;
        this.component = component;
        this.isHome = isHome;
    }
}
