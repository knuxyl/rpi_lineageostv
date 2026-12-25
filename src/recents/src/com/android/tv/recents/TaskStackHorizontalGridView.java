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

import android.animation.Animator;
import android.animation.AnimatorListenerAdapter;
import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Rect;
import android.util.AttributeSet;
import android.view.Gravity;
import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;
import android.view.View.MeasureSpec;
import android.view.animation.DecelerateInterpolator;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * The horizontal row of TV task cards.
 *
 * <p>This is the same layout the Shield implementation gets from Leanback's
 * {@code HorizontalGridView}, without the support library dependency: a
 * horizontally scrolling row whose first and last cards can sit in the centre
 * of the screen.  D-pad navigation is explicit, so moving to an older task
 * never accidentally enters the dismiss state.
 *
 * <p>Centring is owned by this view alone.  The target offset is derived from
 * the card's index and the row's geometry, so it cannot be computed from a
 * stale child width, and it is applied on every animation frame, so no other
 * scroll can shorten it.  The selected card is also re-centred after every
 * layout pass, which covers a padding change, a size change and a row that was
 * built before the first measurement.
 */
public class TaskStackHorizontalGridView extends HorizontalScrollView {
    private static final long CENTER_DURATION_MS = 220;

    private final LinearLayout mRow;
    private final List<TaskCardView> mCards = new ArrayList<>();
    private TaskCardView.Host mHost;
    private int mSelected;
    private ValueAnimator mCenterAnimator;
    private int mCenterTarget = -1;

    public TaskStackHorizontalGridView(Context context) {
        this(context, null);
    }

    public TaskStackHorizontalGridView(Context context, AttributeSet attrs) {
        this(context, attrs, 0);
    }

    public TaskStackHorizontalGridView(Context context, AttributeSet attrs, int defStyleAttr) {
        super(context, attrs, defStyleAttr);
        setFillViewport(true);
        setHorizontalScrollBarEnabled(false);
        setOverScrollMode(OVER_SCROLL_NEVER);
        setClipChildren(false);
        setClipToPadding(false);

        mRow = new LinearLayout(context);
        mRow.setOrientation(LinearLayout.HORIZONTAL);
        mRow.setGravity(Gravity.CENTER_VERTICAL);
        mRow.setClipChildren(false);
        mRow.setClipToPadding(false);
        addView(mRow, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.MATCH_PARENT));
    }

    void setHost(TaskCardView.Host host) {
        mHost = host;
    }

    void setTasks(List<TaskItem> tasks) {
        cancelCenter();
        mRow.removeAllViews();
        mCards.clear();
        mSelected = 0;

        LayoutInflater inflater = LayoutInflater.from(getContext());
        int cardWidth = getResources().getDimensionPixelSize(R.dimen.recents_card_width);
        int spacing = getResources().getDimensionPixelSize(R.dimen.recents_card_spacing);
        for (TaskItem task : tasks) {
            TaskCardView card = (TaskCardView) inflater.inflate(R.layout.task_card, mRow, false);
            card.setHost(mHost);
            card.bind(task);
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                    cardWidth, ViewGroup.LayoutParams.WRAP_CONTENT);
            params.setMargins(spacing / 2, 0, spacing / 2, 0);
            card.setLayoutParams(params);
            card.setOnFocusChangeListener((view, hasFocus) -> {
                if (hasFocus) {
                    int index = mCards.indexOf((TaskCardView) view);
                    if (index >= 0) {
                        mSelected = index;
                        updateSelectionState();
                    }
                    centerOn((TaskCardView) view, true);
                }
            });
            mCards.add(card);
            mRow.addView(card);
        }
        updateSelectionState();
        updateGeometry(getWidth());
    }

    List<TaskCardView> getCards() {
        return Collections.unmodifiableList(mCards);
    }

    int getCardCount() {
        return mCards.size();
    }

    TaskCardView getSelectedCard() {
        if (mCards.isEmpty()) {
            return null;
        }
        mSelected = Math.max(0, Math.min(mSelected, mCards.size() - 1));
        return mCards.get(mSelected);
    }

    int getSelectedTaskId() {
        TaskCardView card = getSelectedCard();
        return card == null || card.getTask() == null ? -1 : card.getTask().taskId;
    }

    /** The unscaled height of a task card, measured or from the dimensions. */
    int getCardHeight() {
        TaskCardView card = getSelectedCard();
        if (card != null && card.getHeight() > 0) {
            return card.getHeight();
        }
        return getResources().getDimensionPixelSize(R.dimen.recents_title_height)
                + getResources().getDimensionPixelSize(R.dimen.recents_screenshot_height)
                + getResources().getDimensionPixelSize(R.dimen.recents_dismiss_height);
    }

    /**
     * The card row's top edge in this view's coordinates, which places the
     * Close all control below the card row.  Before the first layout the card
     * height is taken from the dimensions.
     */
    int getCardTop() {
        TaskCardView card = getSelectedCard();
        if (card != null && card.getHeight() > 0) {
            return getTop() + getPaddingTop() + mRow.getTop() + card.getTop();
        }
        int height = getHeight() - getPaddingTop() - getPaddingBottom();
        int cardHeight = getCardHeight();
        return getTop() + getPaddingTop() + Math.max(0, (height - cardHeight) / 2);
    }

    private void updateSelectionState() {
        for (int i = 0; i < mCards.size(); i++) {
            mCards.get(i).setCardSelected(i == mSelected);
        }
    }

    void select(int index, boolean requestFocus) {
        if (mCards.isEmpty()) {
            return;
        }
        mSelected = Math.max(0, Math.min(index, mCards.size() - 1));
        updateSelectionState();
        TaskCardView card = mCards.get(mSelected);
        if (requestFocus && !card.hasFocus()) {
            card.requestFocus();
        }
        if (card.hasFocus()) {
            centerOn(card, true);
        }
    }

    void requestFocusOnSelected() {
        TaskCardView card = getSelectedCard();
        if (card != null && !card.hasFocus()) {
            card.requestFocus();
        }
    }

    void requestFocusOnSelectedDismiss() {
        TaskCardView card = getSelectedCard();
        if (card != null) {
            card.focusDismiss();
        }
    }

    void moveSelection(int delta) {
        if (!mCards.isEmpty()) {
            select(mSelected + delta, true);
        }
    }

    void removeCard(TaskCardView card) {
        int index = mCards.indexOf(card);
        if (index < 0) {
            return;
        }
        mCards.remove(index);
        mRow.removeView(card);
        if (mCards.isEmpty()) {
            cancelCenter();
            return;
        }
        if (mSelected > index) {
            mSelected--;
        } else if (mSelected == index) {
            mSelected = Math.min(index, mCards.size() - 1);
        }
        updateSelectionState();
        updateGeometry(getWidth());
        post(() -> {
            TaskCardView selected = getSelectedCard();
            if (selected != null && !selected.hasFocus()) {
                selected.requestFocus();
            }
            snapToSelected();
        });
    }

    /**
     * Sizes the row for the current viewport and card count.  The side padding
     * centres the first and last cards, and the explicit row width makes the
     * scroll range end exactly at the last card.  This must run before the row
     * is measured: HorizontalScrollView measures its child before onMeasure
     * returns, and padding applied later leaves the measured row too narrow.
     */
    private void updateGeometry(int width) {
        if (width <= 0) {
            return;
        }
        int cardWidth = getResources().getDimensionPixelSize(R.dimen.recents_card_width);
        // The cards carry half the spacing as a start and end margin.  The
        // row's end padding must subtract that half too, or the first and last
        // cards stop half a spacing short of the centre.
        int spacing = getResources().getDimensionPixelSize(R.dimen.recents_card_spacing);
        int side = Math.max(0, (width - cardWidth) / 2 - spacing / 2);
        if (mRow.getPaddingLeft() != side || mRow.getPaddingRight() != side) {
            mRow.setPadding(side, 0, side, 0);
        }
        int rowWidth = Math.max(width,
                side * 2 + mCards.size() * (cardWidth + spacing));
        ViewGroup.LayoutParams params = mRow.getLayoutParams();
        if (params != null && params.width != rowWidth) {
            params.width = rowWidth;
            mRow.requestLayout();
        }
    }

    @Override
    protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
        updateGeometry(MeasureSpec.getSize(widthMeasureSpec));
        super.onMeasure(widthMeasureSpec, heightMeasureSpec);
    }

    /**
     * The scroll offset that puts the card in the middle.  A laid-out row is
     * measured directly; otherwise the offset comes from the index and the
     * row's own geometry, so it never depends on a child width that the next
     * layout pass has not written yet.
     */
    private int targetScrollFor(TaskCardView card) {
        int width = getWidth();
        if (width <= 0 || card == null) {
            return -1;
        }
        int max = scrollRange();
        if (card.getWidth() > 0 && mRow.getWidth() > 0 && mRow.isLaidOut()) {
            int x = card.getLeft() + card.getWidth() / 2 - width / 2;
            return Math.max(0, Math.min(x, max));
        }
        int index = mCards.indexOf(card);
        if (index < 0) {
            return -1;
        }
        int cardWidth = getResources().getDimensionPixelSize(R.dimen.recents_card_width);
        int spacing = getResources().getDimensionPixelSize(R.dimen.recents_card_spacing);
        int step = cardWidth + spacing;
        int side = Math.max(0, (width - cardWidth) / 2 - spacing / 2);
        int center = side + index * step + spacing / 2 + cardWidth / 2;
        return Math.max(0, Math.min(center - width / 2, max));
    }

    private int scrollRange() {
        int width = getWidth();
        int cardWidth = getResources().getDimensionPixelSize(R.dimen.recents_card_width);
        int spacing = getResources().getDimensionPixelSize(R.dimen.recents_card_spacing);
        int side = Math.max(0, (width - cardWidth) / 2 - spacing / 2);
        int rowWidth = side * 2 + mCards.size() * (cardWidth + spacing);
        return Math.max(0, rowWidth - width);
    }

    private void centerOn(TaskCardView card, boolean smooth) {
        int target = targetScrollFor(card);
        if (target < 0) {
            return;
        }
        if (mCenterAnimator != null && mCenterTarget == target) {
            return;
        }
        cancelCenter();
        if (!smooth || Math.abs(target - getScrollX()) <= 1) {
            scrollTo(target, 0);
            return;
        }
        final ValueAnimator animator = ValueAnimator.ofInt(getScrollX(), target);
        final int end = target;
        animator.setDuration(CENTER_DURATION_MS);
        animator.setInterpolator(new DecelerateInterpolator());
        animator.addUpdateListener(a -> scrollTo((Integer) a.getAnimatedValue(), 0));
        animator.addListener(new AnimatorListenerAdapter() {
            @Override
            public void onAnimationEnd(Animator animation) {
                if (mCenterAnimator != animator) {
                    // A newer selection already owns the position.
                    return;
                }
                mCenterAnimator = null;
                mCenterTarget = -1;
                scrollTo(end, 0);
            }
        });
        mCenterAnimator = animator;
        mCenterTarget = target;
        animator.start();
    }

    /**
     * Puts the selected card back in the middle without animation.  Called
     * after every layout pass: a row that was measured before its cards had
     * their widths, a padding change or a window size change otherwise leaves
     * the highlighted card at the edge of the screen.
     */
    private void snapToSelected() {
        TaskCardView card = getSelectedCard();
        if (card == null) {
            return;
        }
        int target = targetScrollFor(card);
        if (target < 0) {
            return;
        }
        cancelCenter();
        if (getScrollX() != target) {
            scrollTo(target, 0);
        }
    }

    private void cancelCenter() {
        ValueAnimator animator = mCenterAnimator;
        mCenterAnimator = null;
        mCenterTarget = -1;
        if (animator != null) {
            animator.cancel();
        }
    }

    @Override
    protected void onLayout(boolean changed, int l, int t, int r, int b) {
        super.onLayout(changed, l, t, r, b);
        snapToSelected();
    }

    @Override
    protected void onSizeChanged(int w, int h, int oldw, int oldh) {
        super.onSizeChanged(w, h, oldw, oldh);
        updateGeometry(w);
    }

    @Override
    protected void onDetachedFromWindow() {
        cancelCenter();
        super.onDetachedFromWindow();
    }

    /**
     * The framework scrolls a focused child only until its edge becomes
     * visible, which leaves the enlarged card half off the screen and races
     * the centring animation.  Recents always centres the card the request is
     * for.
     */
    @Override
    public boolean requestChildRectangleOnScreen(View child, Rect rectangle, boolean immediate) {
        if (mCards.isEmpty()) {
            return super.requestChildRectangleOnScreen(child, rectangle, immediate);
        }
        centerOn(cardForRectangle(rectangle), !immediate);
        return true;
    }

    private TaskCardView cardForRectangle(Rect rectangle) {
        if (rectangle != null) {
            int x = rectangle.centerX();
            for (TaskCardView card : mCards) {
                if (x >= card.getLeft() && x <= card.getRight()) {
                    return card;
                }
            }
        }
        return getSelectedCard();
    }
}
