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

import android.app.Activity;
import android.app.ActivityManager;
import android.app.TaskInfo;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ActivityInfo;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.drawable.BitmapDrawable;
import android.graphics.drawable.Drawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.KeyEvent;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;

/**
 * The TV recents surface.
 *
 * <p>It is started by SystemUI's recents implementation, exactly as a device
 * built with recents support starts its own recents activity.  It is excluded
 * from the task list, so it never appears as a card.
 */
public class RecentsTvActivity extends Activity implements TaskCardView.Host {
    private static final String TAG = "RecentsTvActivity";
    private static final int MAX_TASKS = 20;
    private static final int SNAPSHOT_RETRIES = 3;
    private static final long SNAPSHOT_RETRY_MS = 300;
    // Only the cards around the selection carry a live mirror.  A stopped task
    // has no surface buffer to mirror, so its card keeps the snapshot
    // underneath; cards outside the range do the same.
    private static final int MIRROR_RANGE = 2;
    private static final String ACTION_HIDE_RECENTS =
            "com.android.tv.recents.action.HIDE_RECENTS";
    private static final String EXTRA_RETURN_TASK_ID =
            "com.android.tv.recents.extra.RETURN_TASK_ID";

    private ActivityManager mActivityManager;
    private PackageManager mPackageManager;
    private RecentsTvView mRecentsView;
    private TaskStackHorizontalGridView mGrid;
    private Handler mHandler;
    private ExecutorService mExecutor;
    private int mReturnTaskId = -1;
    private boolean mResumed;
    private boolean mRegistered;
    private boolean mClosingAll;
    private int mSnapshotGeneration;

    private Object mTaskManager;
    private Method mGetAllRootTaskInfos;
    private Method mUpdateTaskMirror;
    private Method mRemoveTaskMirror;
    private Method mRemoveAllTaskMirrors;
    private final Map<Integer, Rect> mMirrors = new HashMap<>();

    private final Runnable mMirrorTicker = new Runnable() {
        @Override
        public void run() {
            if (!mResumed) {
                return;
            }
            updateTaskMirrors();
            mGrid.postOnAnimation(this);
        }
    };

    private final BroadcastReceiver mHideReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            finish();
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        mActivityManager = getSystemService(ActivityManager.class);
        mPackageManager = getPackageManager();
        mHandler = new Handler(Looper.getMainLooper());
        mExecutor = Executors.newFixedThreadPool(2);
        loadTaskMirrorApi();

        setContentView(R.layout.recents_tv);
        mReturnTaskId = getIntent().getIntExtra(EXTRA_RETURN_TASK_ID, -1);
        if (mReturnTaskId <= 0 || mReturnTaskId == getTaskId()) {
            mReturnTaskId = -1;
            rememberReturnTask();
        }
        mRecentsView = findViewById(R.id.recents_view);
        mGrid = mRecentsView.getGrid();
        mRecentsView.setHost(this);
        mRecentsView.setOnCloseAllAction(this::onCloseAll);

        Window window = getWindow();
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        window.setStatusBarColor(Color.TRANSPARENT);
        window.setNavigationBarColor(Color.TRANSPARENT);
        WindowInsetsController controller = window.getInsetsController();
        if (controller != null) {
            controller.hide(WindowInsets.Type.systemBars());
            controller.setSystemBarsBehavior(
                    WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        mResumed = true;
        IntentFilter filter = new IntentFilter(ACTION_HIDE_RECENTS);
        registerReceiver(mHideReceiver, filter, "android.permission.MANAGE_ACTIVITY_TASKS",
                null, Context.RECEIVER_EXPORTED);
        mRegistered = true;
        refresh();
        mGrid.post(this::requestGridFocus);
        mGrid.postOnAnimation(mMirrorTicker);
    }

    @Override
    protected void onPause() {
        mResumed = false;
        mGrid.removeCallbacks(mMirrorTicker);
        if (mRegistered) {
            unregisterReceiver(mHideReceiver);
            mRegistered = false;
        }
        super.onPause();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        if (mResumed) {
            // The long-press Home action is a toggle: a second press while
            // recents is already showing closes it and reveals what was below.
            dismissToPreviousTask();
        } else {
            int returnTaskId = intent.getIntExtra(EXTRA_RETURN_TASK_ID, -1);
            if (returnTaskId > 0 && returnTaskId != getTaskId()) {
                mReturnTaskId = returnTaskId;
            }
            refresh();
        }
    }

    @Override
    protected void onStop() {
        super.onStop();
        if (!isChangingConfigurations()) {
            finish();
        }
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        removeAllTaskMirrors();
        mExecutor.shutdownNow();
        mHandler.removeCallbacksAndMessages(null);
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) {
            requestGridFocus();
        }
    }

    private void requestGridFocus() {
        if (mGrid != null && mGrid.getCardCount() > 0) {
            mGrid.requestFocusOnSelected();
        }
    }

    private void rememberReturnTask() {
        try {
            List<ActivityManager.RunningTaskInfo> tasks = mActivityManager.getRunningTasks(2);
            for (ActivityManager.RunningTaskInfo task : tasks) {
                if (task.id == getTaskId()) {
                    continue;
                }
                mReturnTaskId = task.id;
                return;
            }
        } catch (SecurityException e) {
            Log.w(TAG, "Cannot read the task to return to", e);
        }
    }

    private void dismissToPreviousTask() {
        if (mReturnTaskId > 0 && mReturnTaskId != getTaskId()) {
            try {
                mActivityManager.moveTaskToFront(mReturnTaskId, 0);
                return;
            } catch (SecurityException e) {
                Log.w(TAG, "Cannot restore the previous task", e);
            }
        }
        finish();
    }

    /**
     * Finds the package Android currently resolves as the default HOME
     * activity.  The launcher's internal pages (for example Google TV's
     * dashboard/settings tab) run in their own tasks, so only this package's
     * HOME task is the launcher card.
     */
    private String resolveDefaultHomePackage() {
        Intent home = new Intent(Intent.ACTION_MAIN);
        home.addCategory(Intent.CATEGORY_HOME);
        try {
            ResolveInfo resolved = mPackageManager.resolveActivity(
                    home, PackageManager.MATCH_DEFAULT_ONLY);
            if (resolved != null && resolved.activityInfo != null) {
                return resolved.activityInfo.packageName;
            }
        } catch (RuntimeException e) {
            Log.w(TAG, "Cannot resolve the default launcher", e);
        }
        return null;
    }

    private ComponentName homeComponent(ActivityManager.RunningTaskInfo task) {
        ComponentName component = task.baseIntent.getComponent();
        if (component == null) {
            component = task.topActivity;
        }
        if (component == null) {
            component = task.baseActivity;
        }
        return component;
    }

    /**
     * Finds the default launcher's HOME task.  ActivityManager.getRecentTasks
     * omits ACTIVITY_TYPE_HOME tasks completely, so the launcher card comes
     * from getRunningTasks instead.  Ask for every running task: the HOME task
     * can fall outside the recent-task window when many tasks are open.
     */
    private ActivityManager.RunningTaskInfo findDefaultHomeTask(String defaultHomePackage) {
        if (defaultHomePackage == null) {
            return null;
        }
        List<ActivityManager.RunningTaskInfo> runningTasks = null;
        try {
            runningTasks = mActivityManager.getRunningTasks(Integer.MAX_VALUE);
        } catch (SecurityException e) {
            Log.w(TAG, "Cannot read running tasks for the launcher", e);
        }
        if (runningTasks == null) {
            return null;
        }
        for (ActivityManager.RunningTaskInfo task : runningTasks) {
            if (task == null || task.baseIntent == null
                    || !task.baseIntent.hasCategory(Intent.CATEGORY_HOME)) {
                continue;
            }
            ComponentName component = homeComponent(task);
            if (component != null
                    && defaultHomePackage.equals(component.getPackageName())) {
                return task;
            }
        }
        return null;
    }

    /**
     * Reads TaskInfo.lastActiveTime reflectively: the public SDK hides the
     * field, but it lets the HOME task merge into the recent-task order instead
     * of being pinned to one end of the row.  A failure appends the card.
     */
    private static long getLastActiveTime(TaskInfo task) {
        try {
            return TaskInfo.class.getField("lastActiveTime").getLong(task);
        } catch (ReflectiveOperationException | RuntimeException e) {
            return 0;
        }
    }

    private void refresh() {
        mClosingAll = false;
        removeAllTaskMirrors();
        final int generation = ++mSnapshotGeneration;
        List<ActivityManager.RecentTaskInfo> recentTasks = null;
        try {
            recentTasks = mActivityManager.getRecentTasks(MAX_TASKS,
                    ActivityManager.RECENT_IGNORE_UNAVAILABLE);
        } catch (SecurityException e) {
            Log.w(TAG, "Cannot read recent tasks", e);
        }

        String selectedPackage = mGrid.getCardCount() > 0
                && mGrid.getSelectedCard() != null
                && mGrid.getSelectedCard().getTask() != null
                && mGrid.getSelectedCard().getTask().component != null
                ? mGrid.getSelectedCard().getTask().component.getPackageName() : null;
        int selectedTaskId = mGrid.getSelectedTaskId();
        String defaultHomePackage = resolveDefaultHomePackage();
        ActivityManager.RunningTaskInfo homeTask = findDefaultHomeTask(defaultHomePackage);
        ComponentName homeComponent = homeTask == null ? null : homeComponent(homeTask);
        TaskItem homeItem = homeTask != null && homeComponent != null
                ? buildItem(homeTask, homeComponent, true) : null;
        long homeActiveTime = homeTask == null ? 0 : getLastActiveTime(homeTask);

        List<TaskItem> items = new ArrayList<>();
        Set<Integer> seen = new HashSet<>();
        boolean homeInserted = false;
        if (recentTasks != null) {
            for (ActivityManager.RecentTaskInfo task : recentTasks) {
                if (task == null || task.baseIntent == null || task.taskId < 0
                        || !seen.add(task.taskId)) {
                    continue;
                }
                ComponentName component = task.baseIntent.getComponent();
                if (component == null
                        || getPackageName().equals(component.getPackageName())
                        || "com.android.systemui".equals(component.getPackageName())) {
                    continue;
                }
                String packageName = component.getPackageName();
                boolean isHome = task.baseIntent.hasCategory(Intent.CATEGORY_HOME);
                if (defaultHomePackage != null && defaultHomePackage.equals(packageName)) {
                    // The default launcher comes only from its actual HOME task
                    // found above; drop its internal dashboard/settings tasks.
                    continue;
                }
                if (isHome) {
                    // Other HOME activities (setup wizards, fallback home or a
                    // non-default launcher) are not app tasks in recents.
                    continue;
                }
                if (homeItem != null && !homeInserted
                        && homeTask.taskId != task.taskId) {
                    long taskActiveTime = getLastActiveTime(task);
                    if (homeActiveTime > 0 && taskActiveTime > 0
                            && homeActiveTime >= taskActiveTime) {
                        items.add(homeItem);
                        seen.add(homeTask.taskId);
                        homeInserted = true;
                        if (items.size() == MAX_TASKS) {
                            break;
                        }
                    }
                }
                items.add(buildItem(task, component, false));
                if (items.size() == MAX_TASKS) {
                    break;
                }
            }
        }
        if (homeItem != null && !homeInserted
                && items.size() < MAX_TASKS && !seen.contains(homeTask.taskId)) {
            items.add(homeItem);
        }

        mRecentsView.showTasks(items);
        if (items.isEmpty()) {
            return;
        }

        int selected = 0;
        if (selectedTaskId >= 0) {
            for (int i = 0; i < items.size(); i++) {
                if (items.get(i).taskId == selectedTaskId) {
                    selected = i;
                    break;
                }
            }
        } else if (selectedPackage != null) {
            for (int i = 0; i < items.size(); i++) {
                if (selectedPackage.equals(items.get(i).component.getPackageName())) {
                    selected = i;
                    break;
                }
            }
        }
        mGrid.select(selected, true);
        loadSnapshots(items, generation);
    }

    private TaskItem buildItem(TaskInfo task, ComponentName component, boolean isHome) {
        Bitmap iconBitmap = null;
        if (task.taskDescription != null) {
            iconBitmap = task.taskDescription.getIcon();
        }

        Drawable icon = iconBitmap == null ? null
                : new BitmapDrawable(getResources(), iconBitmap);
        if (icon == null) {
            try {
                icon = mPackageManager.getActivityIcon(component);
            } catch (PackageManager.NameNotFoundException ignored) {
                // Try the application below.
            }
        }
        if (icon == null) {
            try {
                icon = mPackageManager.getApplicationIcon(component.getPackageName());
            } catch (PackageManager.NameNotFoundException ignored) {
                // Leave the card without an icon.
            }
        }

        // The application label is the name the TV launcher shows on the app
        // card.  The task description label and the activity label are the next
        // sources, and the package name is only the last resort: the task
        // description often carries the package name instead of the app name.
        // The manifest holds QUERY_ALL_PACKAGES, because without it the package
        // manager hides most other packages from this app and every lookup here
        // fails.
        CharSequence label = null;
        try {
            ApplicationInfo info = mPackageManager.getApplicationInfo(
                    component.getPackageName(), 0);
            label = mPackageManager.getApplicationLabel(info);
        } catch (PackageManager.NameNotFoundException ignored) {
            // Try the task description and activity labels below.
        }
        if (label == null || label.length() == 0) {
            CharSequence described = task.taskDescription == null
                    ? null : task.taskDescription.getLabel();
            if (described != null && described.length() > 0
                    && !component.getPackageName().contentEquals(described)) {
                label = described;
            }
        }
        if (label == null || label.length() == 0) {
            try {
                ActivityInfo info = mPackageManager.getActivityInfo(component, 0);
                label = info.loadLabel(mPackageManager);
            } catch (PackageManager.NameNotFoundException ignored) {
                // Use the package name below.
            }
        }
        if (label == null || label.length() == 0) {
            label = component.getPackageName();
        }
        if (component.getPackageName().contentEquals(label)) {
            Log.w(TAG, "No app label for " + component.flattenToShortString());
        }

        Drawable banner = null;
        try {
            banner = mPackageManager.getActivityBanner(component);
        } catch (PackageManager.NameNotFoundException ignored) {
            // Fall back to the icon.
        }
        if (banner == null) {
            try {
                banner = mPackageManager.getApplicationBanner(component.getPackageName());
            } catch (PackageManager.NameNotFoundException ignored) {
                // Fall back to the icon.
            }
        }

        return new TaskItem(task.taskId, label, icon, banner, task.baseIntent, component,
                isHome);
    }

    private void loadSnapshots(List<TaskItem> items, int generation) {
        for (TaskItem item : items) {
            requestSnapshot(item.taskId, item.isHome, 0, generation);
        }
    }

    /**
     * Asks for one task snapshot and retries a miss: the task that has just
     * moved behind recents is recorded during the transition, so its first
     * lookup can arrive before the snapshot exists.  A newer refresh cancels
     * the work for the old row, so a late result cannot touch a new card.
     */
    private void requestSnapshot(int taskId, boolean isHome, int attempt, int generation) {
        if (mExecutor.isShutdown() || generation != mSnapshotGeneration) {
            return;
        }
        try {
            mExecutor.execute(() -> {
                Bitmap bitmap = loadSnapshot(taskId, isHome);
                if (generation != mSnapshotGeneration) {
                    return;
                }
                if (bitmap != null) {
                    mHandler.post(() -> applySnapshot(taskId, bitmap, generation));
                } else if (attempt < SNAPSHOT_RETRIES) {
                    mHandler.postDelayed(
                            () -> requestSnapshot(taskId, isHome, attempt + 1, generation),
                            SNAPSHOT_RETRY_MS);
                }
            });
        } catch (RejectedExecutionException ignored) {
            // The activity is finishing and the card is gone.
        }
    }

    private void applySnapshot(int taskId, Bitmap bitmap, int generation) {
        if (generation != mSnapshotGeneration) {
            return;
        }
        for (TaskCardView card : mGrid.getCards()) {
            if (card.getTask() != null && card.getTask().taskId == taskId) {
                card.setScreenshot(taskId, bitmap);
                break;
            }
        }
    }

    /**
     * Loads the task snapshot, retrying a HOME miss by the root task id on
     * framework images that key the launcher snapshot to its root task rather
     * than its leaf task.  New images key the leaf task, so that query is
     * tried first.
     */
    private Bitmap loadSnapshot(int taskId, boolean isHome) {
        Bitmap bitmap = loadTaskSnapshot(taskId);
        if (bitmap == null && isHome) {
            int rootTaskId = findHomeRootTaskId(taskId);
            if (rootTaskId > 0 && rootTaskId != taskId) {
                bitmap = loadTaskSnapshot(rootTaskId);
                if (bitmap != null) {
                    Log.i(TAG, "Loaded HOME snapshot from root task " + rootTaskId
                            + " for leaf task " + taskId);
                }
            }
        }
        return bitmap;
    }

    /**
     * Finds the root task that contains a HOME leaf task.  Older framework
     * images record the launcher snapshot under the HOME root task id, while
     * the launcher card is built from the leaf task returned by getRunningTasks.
     */
    private int findHomeRootTaskId(int leafTaskId) {
        if (mTaskManager == null || mGetAllRootTaskInfos == null) {
            return -1;
        }
        try {
            Object result = mGetAllRootTaskInfos.invoke(mTaskManager);
            if (!(result instanceof List<?>)) {
                return -1;
            }
            for (Object root : (List<?>) result) {
                if (root == null) {
                    continue;
                }
                Field childIdsField = root.getClass().getField("childTaskIds");
                Object childIdsValue = childIdsField.get(root);
                if (!(childIdsValue instanceof int[])) {
                    continue;
                }
                for (int childId : (int[]) childIdsValue) {
                    if (childId != leafTaskId) {
                        continue;
                    }
                    Field taskIdField = root.getClass().getField("taskId");
                    int rootTaskId = taskIdField.getInt(root);
                    if (rootTaskId > 0 && rootTaskId != leafTaskId) {
                        return rootTaskId;
                    }
                }
            }
        } catch (ReflectiveOperationException | RuntimeException e) {
            Log.i(TAG, "Cannot resolve the HOME root task for " + leafTaskId, e);
        }
        return -1;
    }

    /**
     * Reads the system task snapshot through the platform snapshot manager.
     * The public SDK does not expose the manager, so a platform-signed app can
     * reach it reflectively; any failure simply leaves the card on its banner
     * or icon, which is the Shield fallback order.
     */
    private Bitmap loadTaskSnapshot(int taskId) {
        try {
            Class<?> managerClass = Class.forName("android.window.TaskSnapshotManager");
            Object manager = managerClass.getMethod("getInstance").invoke(null);
            Object snapshot = managerClass
                    .getMethod("getTaskSnapshot", int.class, int.class)
                    .invoke(manager, taskId, 3);
            if (snapshot == null) {
                return null;
            }
            Bitmap copy = null;
            try {
                Bitmap bitmap = (Bitmap) snapshot.getClass().getMethod("wrapToBitmap")
                        .invoke(snapshot);
                if (bitmap != null) {
                    // wrapToBitmap returns a bitmap backed by the snapshot's
                    // hardware buffer. closeBuffer() releases that buffer, so the
                    // copy must be made while it is still open; copying after the
                    // finally block produced an empty grey card.
                    copy = copyForCard(bitmap);
                }
            } finally {
                snapshot.getClass().getMethod("closeBuffer").invoke(snapshot);
            }
            return copy;
        } catch (Throwable t) {
            Log.i(TAG, "Task snapshot for " + taskId + " unavailable; using app artwork", t);
            return null;
        }
    }

    /**
     * Copies the snapshot into a software bitmap no larger than the card.  A
     * full-screen copy is several megabytes, and twenty of them would fill the
     * heap of this 4 GB device.
     */
    private Bitmap copyForCard(Bitmap source) {
        int maxWidth = getResources().getDimensionPixelSize(R.dimen.recents_card_width);
        int maxHeight = getResources()
                .getDimensionPixelSize(R.dimen.recents_screenshot_height);
        Bitmap software = source;
        if (source.getConfig() == Bitmap.Config.HARDWARE) {
            // wrapToBitmap returns a bitmap backed by the snapshot's hardware
            // buffer, and a software Canvas refuses to draw it.  Bitmap.copy is
            // the supported way to read those pixels back (a GPU readback), so
            // the snapshot path must make a software copy before it scales.
            software = source.copy(Bitmap.Config.ARGB_8888, false);
            if (software == null) {
                Log.w(TAG, "Cannot read the hardware task snapshot");
                return null;
            }
        }
        int width = source.getWidth();
        int height = source.getHeight();
        float scale = Math.min(1.0f,
                Math.min((float) maxWidth / width, (float) maxHeight / height));
        int scaledWidth = Math.max(1, Math.round(width * scale));
        int scaledHeight = Math.max(1, Math.round(height * scale));
        Bitmap copy = Bitmap.createBitmap(scaledWidth, scaledHeight,
                Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(copy);
        canvas.drawBitmap(software, null, new Rect(0, 0, scaledWidth, scaledHeight),
                new Paint(Paint.FILTER_BITMAP_FLAG));
        return copy;
    }

    /**
     * Loads the platform calls that mirror a task's surface into this
     * activity's window.  The public SDK does not expose them, so they are
     * reached reflectively; an older build without them keeps the snapshots.
     */
    private void loadTaskMirrorApi() {
        try {
            Class<?> managerClass = Class.forName("android.app.ActivityTaskManager");
            mTaskManager = managerClass.getMethod("getService").invoke(null);
        } catch (Throwable t) {
            Log.i(TAG, "Activity task manager unavailable", t);
            mTaskManager = null;
            return;
        }
        try {
            mGetAllRootTaskInfos = mTaskManager.getClass().getMethod("getAllRootTaskInfos");
        } catch (Throwable t) {
            Log.i(TAG, "Root task lookup unavailable", t);
            mGetAllRootTaskInfos = null;
        }
        try {
            mUpdateTaskMirror = mTaskManager.getClass().getMethod("updateTaskMirror",
                    int.class, int.class, int.class, int.class, int.class,
                    float.class, float.class);
            mRemoveTaskMirror = mTaskManager.getClass().getMethod("removeTaskMirror", int.class);
            mRemoveAllTaskMirrors = mTaskManager.getClass().getMethod("removeAllTaskMirrors");
        } catch (Throwable t) {
            Log.i(TAG, "Live task mirrors unavailable; showing task snapshots", t);
            mUpdateTaskMirror = null;
            mRemoveTaskMirror = null;
            mRemoveAllTaskMirrors = null;
        }
    }

    /**
     * Keeps a live mirror of each near card's task on the card.  The platform
     * owns the mirror layer and the task surface, so this app only says where
     * the card is; the row's scroll and the card's focus scale both move the
     * card, and this runs every frame while recents is showing.  A stopped
     * task has no surface buffer, so the snapshot underneath remains visible.
     */
    private void updateTaskMirrors() {
        if (mUpdateTaskMirror == null || mTaskManager == null) {
            return;
        }
        List<TaskCardView> cards = mGrid.getCards();
        Set<Integer> cardTaskIds = new HashSet<>();
        TaskCardView selected = mGrid.getSelectedCard();
        int selectedIndex = selected == null ? -1 : cards.indexOf(selected);
        for (int i = 0; i < cards.size(); i++) {
            TaskCardView card = cards.get(i);
            TaskItem task = card.getTask();
            if (task == null) {
                continue;
            }
            cardTaskIds.add(task.taskId);
            Rect rect = null;
            if (selectedIndex >= 0 && Math.abs(i - selectedIndex) <= MIRROR_RANGE
                    && !card.isDismissing()) {
                rect = card.getLiveRect();
            }
            if (rect == null) {
                removeTaskMirror(task.taskId);
                continue;
            }
            Rect previous = mMirrors.get(task.taskId);
            if (previous != null && previous.equals(rect)) {
                continue;
            }
            try {
                mUpdateTaskMirror.invoke(mTaskManager, task.taskId, rect.left, rect.top,
                        rect.width(), rect.height(), 1.0f, card.getCornerRadius());
                mMirrors.put(task.taskId, rect);
            } catch (Throwable t) {
                Log.i(TAG, "Live task mirror unavailable; showing task snapshots", t);
                mUpdateTaskMirror = null;
                break;
            }
        }
        for (Integer taskId : new ArrayList<>(mMirrors.keySet())) {
            if (!cardTaskIds.contains(taskId)) {
                removeTaskMirror(taskId);
            }
        }
    }

    private void removeTaskMirror(int taskId) {
        if (!mMirrors.containsKey(taskId)) {
            return;
        }
        mMirrors.remove(taskId);
        try {
            if (mRemoveTaskMirror != null && mTaskManager != null) {
                mRemoveTaskMirror.invoke(mTaskManager, taskId);
            }
        } catch (Throwable t) {
            Log.i(TAG, "Cannot remove the live task mirror", t);
        }
    }

    private void removeAllTaskMirrors() {
        mMirrors.clear();
        try {
            if (mRemoveAllTaskMirrors != null && mTaskManager != null) {
                mRemoveAllTaskMirrors.invoke(mTaskManager);
            }
        } catch (Throwable t) {
            Log.i(TAG, "Cannot remove the live task mirrors", t);
        }
    }

    @Override
    public void moveSelection(int delta) {
        mGrid.moveSelection(delta);
    }

    @Override
    public void onLaunch(TaskCardView card) {
        TaskItem task = card.getTask();
        if (task == null) {
            return;
        }
        try {
            mActivityManager.moveTaskToFront(task.taskId, 0);
        } catch (RuntimeException e) {
            refresh();
            return;
        }
        finish();
    }

    /**
     * Removes every task the row is showing, including the HOME task, then
     * leaves recents.  The list is the row's own cards, so a task that is not
     * in the recent list is never touched.  The system relaunches HOME by
     * itself when its task is removed.
     */
    private void onCloseAll() {
        if (mClosingAll) {
            return;
        }
        mClosingAll = true;
        List<TaskCardView> cards = new ArrayList<>(mGrid.getCards());
        for (TaskCardView card : cards) {
            TaskItem task = card.getTask();
            if (task != null) {
                removeTask(task.taskId);
            }
        }
        if (cards.isEmpty()) {
            finish();
            return;
        }
        final int[] pending = {cards.size()};
        for (TaskCardView card : cards) {
            card.animateDismiss(() -> {
                if (--pending[0] == 0) {
                    finish();
                }
            });
        }
    }

    @Override
    public void onDismiss(TaskCardView card) {
        if (card.isDismissing()) {
            return;
        }
        card.animateDismiss(() -> {
            TaskItem task = card.getTask();
            if (task != null) {
                removeTask(task.taskId);
            }
            mGrid.removeCard(card);
            if (mGrid.getCardCount() == 0) {
                finish();
            }
        });
    }

    private void removeTask(int taskId) {
        try {
            Class<?> managerClass = Class.forName("android.app.ActivityTaskManager");
            Object manager = managerClass.getMethod("getInstance").invoke(null);
            managerClass.getMethod("removeTask", int.class).invoke(manager, taskId);
        } catch (ReflectiveOperationException e) {
            Log.w(TAG, "Cannot remove task " + taskId, e);
        }
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_DEL || keyCode == KeyEvent.KEYCODE_FORWARD_DEL) {
            TaskCardView card = mGrid.getSelectedCard();
            if (card != null) {
                onDismiss(card);
            }
            return true;
        }
        return super.onKeyDown(keyCode, event);
    }

    @Override
    public void onBackPressed() {
        dismissToPreviousTask();
    }
}
