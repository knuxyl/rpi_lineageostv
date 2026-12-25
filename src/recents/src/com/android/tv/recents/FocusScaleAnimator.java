/*
 * Copyright (C) 2026
 *
 * SPDX-License-Identifier: Apache-2.0
 */

package com.android.tv.recents;

import android.animation.Animator;
import android.animation.AnimatorListenerAdapter;
import android.animation.ValueAnimator;
import android.view.animation.DecelerateInterpolator;

/** Animates one focus-driven scale value from its current value to a target. */
final class FocusScaleAnimator {
    interface Listener {
        void onScaleChanged(float scale);
    }

    private final Listener mListener;
    private float mValue = 1.0f;
    private ValueAnimator mAnimator;

    FocusScaleAnimator(Listener listener) {
        mListener = listener;
    }

    float getValue() {
        return mValue;
    }

    void setValue(float value) {
        cancel();
        mValue = value;
        mListener.onScaleChanged(value);
    }

    void animateTo(float target, long duration) {
        cancel();
        if (Math.abs(target - mValue) < 0.001f) {
            mValue = target;
            mListener.onScaleChanged(target);
            return;
        }
        final ValueAnimator animator = ValueAnimator.ofFloat(mValue, target);
        animator.setDuration(duration);
        animator.setInterpolator(new DecelerateInterpolator());
        animator.addUpdateListener(animation -> {
            mValue = (Float) animation.getAnimatedValue();
            mListener.onScaleChanged(mValue);
        });
        animator.addListener(new AnimatorListenerAdapter() {
            @Override
            public void onAnimationEnd(Animator animation) {
                if (mAnimator == animator) {
                    mAnimator = null;
                }
            }
        });
        mAnimator = animator;
        animator.start();
    }

    void cancel() {
        ValueAnimator animator = mAnimator;
        mAnimator = null;
        if (animator != null) {
            animator.cancel();
        }
    }
}
