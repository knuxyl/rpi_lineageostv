/*
 * Copyright (C) 2026
 *
 * SPDX-License-Identifier: Apache-2.0
 */

package com.android.tv.recents;

import android.content.Context;
import android.graphics.Rect;
import android.util.AttributeSet;
import android.widget.LinearLayout;

/**
 * The single control below the middle task card's Dismiss row that removes
 * every task on the row.
 *
 * <p>It is drawn with the same icon and text size as a card's dismiss control,
 * grows to the shared control focus scale when it owns focus, and takes normal
 * D-pad focus: a second Down from a card's dismiss state moves to it, Up moves
 * to the selected card's Dismiss control, and Select removes every task the
 * row is showing.
 */
public class CloseAllView extends LinearLayout {
    private Runnable mAction;
    private final FocusScaleAnimator mFocusScale;

    public CloseAllView(Context context) {
        this(context, null);
    }

    public CloseAllView(Context context, AttributeSet attrs) {
        this(context, attrs, 0);
    }

    public CloseAllView(Context context, AttributeSet attrs, int defStyleAttr) {
        super(context, attrs, defStyleAttr);
        mFocusScale = new FocusScaleAnimator(this::applyScale);
    }

    private void applyScale(float scale) {
        setScaleX(scale);
        setScaleY(scale);
    }

    @Override
    protected void onFinishInflate() {
        super.onFinishInflate();
        setClickable(true);
        setFocusable(true);
        setFocusableInTouchMode(true);
    }

    void setOnCloseAllAction(Runnable action) {
        mAction = action;
    }

    @Override
    protected void onFocusChanged(boolean gainFocus, int direction, Rect previouslyFocusedRect) {
        super.onFocusChanged(gainFocus, direction, previouslyFocusedRect);
        float scale = gainFocus ? TaskCardView.CONTROL_SCALE : 1.0f;
        mFocusScale.animateTo(scale, TaskCardView.CONTROL_ANIMATION_MS);
    }

    @Override
    protected void onDetachedFromWindow() {
        mFocusScale.cancel();
        super.onDetachedFromWindow();
    }

    @Override
    public boolean performClick() {
        super.performClick();
        if (mAction != null) {
            mAction.run();
        }
        return true;
    }
}
