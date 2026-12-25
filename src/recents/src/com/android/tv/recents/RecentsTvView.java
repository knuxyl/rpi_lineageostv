/*
 * Copyright (C) 2016 The Android Open Source Project
 * Copyright (C) 2026
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.android.tv.recents;

import android.content.Context;
import android.util.AttributeSet;
import android.view.KeyEvent;
import android.view.View;
import android.widget.FrameLayout;

import java.util.List;

/** The top-level recents surface: the task row, its Close all control and the empty state. */
public class RecentsTvView extends FrameLayout {
    private TaskStackHorizontalGridView mGrid;
    private CloseAllView mCloseAll;
    private View mEmpty;

    public RecentsTvView(Context context) {
        this(context, null);
    }

    public RecentsTvView(Context context, AttributeSet attrs) {
        this(context, attrs, 0);
    }

    public RecentsTvView(Context context, AttributeSet attrs, int defStyleAttr) {
        super(context, attrs, defStyleAttr);
    }

    @Override
    protected void onFinishInflate() {
        super.onFinishInflate();
        mGrid = findViewById(R.id.task_list);
        mCloseAll = findViewById(R.id.close_all);
        mEmpty = findViewById(R.id.empty);
        mCloseAll.setOnKeyListener((v, keyCode, event) -> {
            if (event.getAction() == KeyEvent.ACTION_DOWN
                    && keyCode == KeyEvent.KEYCODE_DPAD_UP) {
                if (mGrid != null && mGrid.getCardCount() > 0) {
                    mGrid.requestFocusOnSelectedDismiss();
                    return true;
                }
            }
            return false;
        });
    }

    void setHost(TaskCardView.Host host) {
        if (mGrid != null) {
            mGrid.setHost(host);
        }
    }

    TaskStackHorizontalGridView getGrid() {
        return mGrid;
    }

    void setOnCloseAllAction(Runnable action) {
        if (mCloseAll != null) {
            mCloseAll.setOnCloseAllAction(action);
        }
    }

    void showTasks(List<TaskItem> tasks) {
        mGrid.setTasks(tasks);
        boolean empty = tasks.isEmpty();
        mCloseAll.setVisibility(empty ? GONE : VISIBLE);
        mEmpty.setVisibility(empty ? VISIBLE : GONE);
        mGrid.setVisibility(empty ? GONE : VISIBLE);
        if (!empty) {
            // A task list is rebuilt on every refresh, so the focus that was
            // on the old first card is gone.  Put it back on the selected card
            // once the row has been measured, so the first card is highlighted
            // the moment recents appears.
            post(() -> mGrid.requestFocusOnSelected());
        }
    }

    @Override
    protected void onLayout(boolean changed, int left, int top, int right, int bottom) {
        super.onLayout(changed, left, top, right, bottom);
        positionCloseAll();
    }

    /**
     * Places the Close all control below the middle card's Dismiss row.  The
     * card row is vertically centred, so the control's top edge is the card's
     * bottom edge plus the focused overhang and one gap; the overhang is
     * computed from the card height and focus scale so the enlarged focused
     * card cannot overlap the control.
     */
    private void positionCloseAll() {
        if (mCloseAll == null || mGrid == null) {
            return;
        }
        int cardTop = mGrid.getCardTop();
        int cardHeight = mGrid.getCardHeight();
        int gap = getResources().getDimensionPixelSize(R.dimen.recents_close_all_gap);
        int height = mCloseAll.getMeasuredHeight();
        if (cardTop <= 0 || height <= 0) {
            return;
        }
        int overhang = Math.round(cardHeight * (TaskCardView.getFocusedScale() - 1.0f) / 2f);
        LayoutParams params = (LayoutParams) mCloseAll.getLayoutParams();
        int topMargin = Math.max(0, cardTop + cardHeight + overhang + gap);
        if (params.topMargin != topMargin) {
            params.topMargin = topMargin;
            mCloseAll.setLayoutParams(params);
        }
    }
}
