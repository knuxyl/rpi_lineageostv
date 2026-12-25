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
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.graphics.drawable.BitmapDrawable;
import android.graphics.drawable.Drawable;
import android.util.AttributeSet;
import android.util.TypedValue;
import android.view.KeyEvent;
import android.view.View;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * A single task in the TV recents row.
 *
 * <p>The interaction is the one implemented by the NVIDIA Shield TV recents cards:
 * Down enters the dismiss state and moves focus to its Dismiss control, and a
 * second Down moves to the Close all control below the row. Up from Dismiss
 * returns focus to the card, and Up on the focused card opens it like Select.
 * Left and Right do not move the selection while the dismiss state is active,
 * and Select either switches to the task or removes it. The card is also
 * clickable for a touch or pointer device.
 */
public class TaskCardView extends LinearLayout {
    private static final float FOCUSED_SCALE = 1.25f;
    static final float CONTROL_SCALE = FOCUSED_SCALE;
    private static final long SCALE_DURATION_MS = 160L;
    static final long CONTROL_ANIMATION_MS = 150L;

    interface Host {
        void moveSelection(int delta);

        void onLaunch(TaskCardView card);

        void onDismiss(TaskCardView card);
    }

    private ImageView mImage;
    private ImageView mBadge;
    private TextView mTitle;
    private View mThumbnail;
    private View mDismissArea;

    private TaskItem mTask;
    private Host mHost;
    private boolean mSelected;
    private boolean mDismissState;
    private boolean mDismissing;
    private final FocusScaleAnimator mCardFocusScale;
    private final FocusScaleAnimator mDismissFocusScale;

    public TaskCardView(Context context) {
        this(context, null);
    }

    public TaskCardView(Context context, AttributeSet attrs) {
        this(context, attrs, 0);
    }

    public TaskCardView(Context context, AttributeSet attrs, int defStyleAttr) {
        super(context, attrs, defStyleAttr);
        mCardFocusScale = new FocusScaleAnimator(this::applyCardScale);
        mDismissFocusScale = new FocusScaleAnimator(scale -> applyDismissScale(getScaleX()));
        setFocusable(true);
        setClickable(true);
        setClipChildren(false);
        setClipToPadding(false);
    }

    @Override
    protected void onFinishInflate() {
        super.onFinishInflate();
        mImage = findViewById(R.id.card_view_image);
        mBadge = findViewById(R.id.card_extra_badge);
        mTitle = findViewById(R.id.card_title_text);
        mThumbnail = findViewById(R.id.card_view_thumbnail);
        mDismissArea = findViewById(R.id.dismiss_area);
        mDismissArea.setOnClickListener(v -> {
            if (mTask != null && mHost != null && !mDismissing) {
                mHost.onDismiss(this);
            }
        });
        mDismissArea.setOnFocusChangeListener((v, hasFocus) -> {
            updateDismissVisibility();
            animateDismissScale();
            animateScale();
        });
    }

    void setHost(Host host) {
        mHost = host;
    }

    void bind(TaskItem task) {
        mTask = task;
        mDismissing = false;
        mTitle.setText(task.label);
        mBadge.setImageDrawable(task.icon);
        mBadge.setVisibility(task.icon == null ? GONE : VISIBLE);
        setContentDescription(task.label);
        setImage(task);
        resetVisualState();
    }

    TaskItem getTask() {
        return mTask;
    }

    /** Marks the card as the selected card in the row. */
    void setCardSelected(boolean selected) {
        if (mSelected == selected) {
            return;
        }
        mSelected = selected;
        updateDismissVisibility();
    }

    /** Enters the dismiss state and moves focus to this card's Dismiss control. */
    void focusDismiss() {
        if (mDismissArea == null) {
            return;
        }
        setDismissState(true);
        mDismissArea.setFocusable(true);
        mDismissArea.setFocusableInTouchMode(true);
        mDismissArea.requestFocus();
        // Moving focus from the card itself to its Dismiss child clears the
        // card's own focus first, and onFocusChanged() resets the dismiss state
        // during that transient gap.  Reapply it now that the child owns focus.
        if (isDismissFocused()) {
            setDismissState(true);
        }
    }

    private boolean isDismissFocused() {
        return mDismissArea != null && mDismissArea.hasFocus();
    }

    private void setImage(TaskItem task) {
        mImage.setImageDrawable(null);
        mImage.setPadding(0, 0, 0, 0);
        mImage.setScaleType(ImageView.ScaleType.CENTER_CROP);
        if (task.banner != null) {
            mImage.setImageDrawable(task.banner);
            mImage.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
            int padding = dp(16);
            mImage.setPadding(padding, padding, padding, padding);
        } else if (task.icon != null) {
            mImage.setImageDrawable(task.icon);
            mImage.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
            int padding = dp(48);
            mImage.setPadding(padding, padding, padding, padding);
        }
    }

    /**
     * Replaces the banner or icon with the task snapshot when the snapshot
     * manager returned one.  The task id check prevents a late decode from
     * painting a different card.
     */
    void setScreenshot(int taskId, Bitmap bitmap) {
        if (mTask == null || mTask.taskId != taskId || bitmap == null) {
            return;
        }
        mImage.setPadding(0, 0, 0, 0);
        mImage.setScaleType(ImageView.ScaleType.CENTER_CROP);
        mImage.setImageDrawable(new BitmapDrawable(getResources(), bitmap));
    }

    boolean isDismissing() {
        return mDismissing;
    }

    private void setDismissState(boolean dismissState) {
        if (mDismissState == dismissState) {
            return;
        }
        mDismissState = dismissState;
        // The dismiss control is part of the focused card, not a hidden
        // gesture-only affordance: keep it visible for as long as the card owns
        // focus. The card content stays fully opaque in every state; entering
        // the dismiss state only reveals the card's Dismiss control.
        updateDismissVisibility();
    }

    /**
     * The thumbnail's rectangle in screen coordinates, with the card's focus
     * scale applied.  The platform task mirror is placed on this rectangle, so
     * it follows the row's scroll and the card's enlargement every frame.
     */
    Rect getLiveRect() {
        if (mThumbnail == null || mThumbnail.getWidth() <= 0 || mThumbnail.getHeight() <= 0
                || getWidth() <= 0) {
            return null;
        }
        // getLocationOnScreen maps the point through the view's own matrix and
        // every ancestor's, so the row's scroll and this card's focus scale are
        // already applied.  Only the size is still the layout size, so only it
        // takes the scale; adding the pivot term here would count the scale
        // twice and push the mirror off the card.
        int[] location = new int[2];
        mThumbnail.getLocationOnScreen(location);
        float scale = getScaleX();
        float left = location[0];
        float top = location[1];
        float right = left + mThumbnail.getWidth() * scale;
        float bottom = top + mThumbnail.getHeight() * scale;
        return new Rect(Math.round(left), Math.round(top), Math.round(right), Math.round(bottom));
    }

    /** The focused scale as a fraction, so layout can reserve the exact overhang. */
    static float getFocusedScale() {
        return FOCUSED_SCALE;
    }

    /** The card's scaled corner radius in screen pixels, for the mirror's round corners. */
    float getCornerRadius() {
        return getResources().getDimension(R.dimen.recents_card_corner_radius) * getScaleX();
    }

    private void updateDismissVisibility() {
        if (mDismissArea == null) {
            return;
        }
        boolean visible = hasFocus() || mSelected || mDismissState;
        // Alpha alone hides the control visually while leaving an invisible touch
        // target at the bottom of every card.  Keep the hit target in sync with
        // what the user can see.
        mDismissArea.setClickable(visible);
        mDismissArea.setEnabled(visible);
        mDismissArea.setFocusable(visible);
        mDismissArea.setFocusableInTouchMode(visible);
        mDismissArea.animate()
                .alpha(visible ? 1.0f : 0.0f)
                .setDuration(150)
                .start();
    }

    void animateDismiss(Runnable endAction) {
        if (mDismissing) {
            // The card is already leaving.  A Close all that counted it still
            // needs its callback, or the counter never reaches zero.
            if (endAction != null) {
                post(endAction);
            }
            return;
        }
        mCardFocusScale.cancel();
        mDismissFocusScale.cancel();
        setDismissState(false);
        mDismissing = true;
        animate()
                .alpha(0.0f)
                .translationY(dp(48))
                .setDuration(220)
                .withEndAction(endAction)
                .start();
    }

    private void resetVisualState() {
        mCardFocusScale.cancel();
        mDismissFocusScale.cancel();
        animate().cancel();
        setAlpha(1.0f);
        setTranslationY(0);
        mCardFocusScale.setValue(1.0f);
        mDismissFocusScale.setValue(1.0f);
        setElevation(0);
        mDismissState = false;
        updateDismissVisibility();
    }

    /**
     * Grows or shrinks the card to the focused or hovered size. The Dismiss
     * control owns its own focus scale, so a focused child does not keep the
     * card enlarged.
     */
    private void animateScale() {
        float target = (isFocused() || isHovered()) && !isDismissFocused()
                ? FOCUSED_SCALE : 1.0f;
        mCardFocusScale.animateTo(target, SCALE_DURATION_MS);
    }

    private void applyCardScale(float scale) {
        setScaleX(scale);
        setScaleY(scale);
        applyDismissScale(scale);
        float fraction = Math.max(0f,
                Math.min(1f, (scale - 1.0f) / (FOCUSED_SCALE - 1.0f)));
        setElevation(dp(12) * fraction);
    }

    /**
     * Grows or shrinks the Dismiss row from its current rendered scale to the
     * focused or unfocused size.  The row is counter-scaled against the card's
     * focus scale, so its own scale is 1.0 when unfocused and 1.25 when focused
     * in every card state.
     */
    private void animateDismissScale() {
        if (mDismissArea == null) {
            return;
        }
        float target = mDismissArea.hasFocus() ? CONTROL_SCALE : 1.0f;
        mDismissFocusScale.animateTo(target, CONTROL_ANIMATION_MS);
    }

    /**
     * Applies the card scale and keeps the Dismiss row's own focus scale
     * independent of the card scale.  Multiplying the row's scale by the card
     * scale gives the Dismiss screen scale.
     */
    private void applyDismissScale(float cardScale) {
        if (mDismissArea == null) {
            return;
        }
        float safeCardScale = Math.max(cardScale, 0.01f);
        float inverse = mDismissFocusScale.getValue() / safeCardScale;
        mDismissArea.setScaleX(inverse);
        mDismissArea.setScaleY(inverse);
    }

    @Override
    public void onFocusChanged(boolean gainFocus, int direction,
            android.graphics.Rect previouslyFocusedRect) {
        super.onFocusChanged(gainFocus, direction, previouslyFocusedRect);
        animateScale();
        if (gainFocus && isFocused()) {
            setDismissState(false);
        } else if (!gainFocus && !hasFocus()) {
            setDismissState(false);
        }
        updateDismissVisibility();
    }

    @Override
    public void onHoverChanged(boolean hovered) {
        super.onHoverChanged(hovered);
        animateScale();
    }

    @Override
    protected void onDetachedFromWindow() {
        mCardFocusScale.cancel();
        mDismissFocusScale.cancel();
        super.onDetachedFromWindow();
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (event.getAction() != KeyEvent.ACTION_DOWN) {
            return super.dispatchKeyEvent(event);
        }
        final boolean dismissFocused = isDismissFocused();
        switch (event.getKeyCode()) {
            case KeyEvent.KEYCODE_DPAD_DOWN:
                if (dismissFocused) {
                    View next = mDismissArea.focusSearch(FOCUS_DOWN);
                    return next == null || next.requestFocus() || next == this;
                }
                if (isFocused()) {
                    focusDismiss();
                    return true;
                }
                return super.dispatchKeyEvent(event);
            case KeyEvent.KEYCODE_DPAD_UP:
                if (dismissFocused) {
                    setDismissState(false);
                    requestFocus();
                    return true;
                }
                if (isFocused()) {
                    launchCard();
                    return true;
                }
                return super.dispatchKeyEvent(event);
            case KeyEvent.KEYCODE_DPAD_LEFT:
            case KeyEvent.KEYCODE_DPAD_RIGHT:
                if (dismissFocused || mDismissState) {
                    return true;
                }
                if (isFocused() && mHost != null) {
                    mHost.moveSelection(event.getKeyCode() == KeyEvent.KEYCODE_DPAD_LEFT
                            ? -1 : 1);
                    return true;
                }
                return super.dispatchKeyEvent(event);
            case KeyEvent.KEYCODE_DPAD_CENTER:
            case KeyEvent.KEYCODE_ENTER:
                if (dismissFocused) {
                    if (mHost != null) {
                        mHost.onDismiss(this);
                    }
                    return true;
                }
                if (isFocused()) {
                    launchCard();
                    return true;
                }
                return super.dispatchKeyEvent(event);
            case KeyEvent.KEYCODE_DEL:
            case KeyEvent.KEYCODE_FORWARD_DEL:
                if (mHost != null) {
                    mHost.onDismiss(this);
                }
                return true;
            default:
                return super.dispatchKeyEvent(event);
        }
    }

    private void launchCard() {
        if (mTask != null && mHost != null && !mDismissing) {
            mHost.onLaunch(this);
        }
    }

    @Override
    public boolean performClick() {
        super.performClick();
        if (mTask == null || mHost == null || mDismissing) {
            return true;
        }
        if (mDismissState) {
            mHost.onDismiss(this);
        } else {
            launchCard();
        }
        return true;
    }

    private int dp(int value) {
        return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value,
                getResources().getDisplayMetrics()));
    }
}
