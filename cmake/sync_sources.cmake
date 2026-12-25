# Initialise and sync the LineageOS tree with the local manifest, then restore
# every patched project so repo can check out over it.  A missing checkout is
# always bootstrapped.  LINEAGEOS_GIT syncs the whole existing branch when a
# checkout is present; when it is off, MESA_GIT still updates its own project.
foreach(var REPO DEPS AOSP BRANCH MANIFEST_URL LOCAL_MANIFEST JOBS STAMP PATCH_STAMP SYNC
            LINEAGEOS_GIT MESA_GIT)
  if(NOT DEFINED ${var})
    message(FATAL_ERROR "sync_sources.cmake: ${var} is required")
  endif()
endforeach()

file(MAKE_DIRECTORY "${AOSP}" "${DEPS}/home")
# This stage restores projects, so the patch stage must run again.
file(REMOVE "${PATCH_STAMP}")

set(bootstrap OFF)
if(NOT EXISTS "${AOSP}/.repo/manifests" OR NOT EXISTS "${AOSP}/build/envsetup.sh"
   OR NOT EXISTS "${AOSP}/device/brcm/rpi5")
  set(bootstrap ON)
endif()

# An existing checkout is usable as it is when the network sync is off.
if(NOT SYNC AND NOT bootstrap)
  file(WRITE "${STAMP}" "pinned checkouts\n")
  return()
endif()

execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
  git config --global user.name "LineageOS TV build" RESULT_VARIABLE rc)
execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
  git config --global user.email "build@invalid" RESULT_VARIABLE rc)
execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
  git config --global color.ui never RESULT_VARIABLE rc)

message(STATUS "sync_sources: initialising LineageOS ${BRANCH} in ${AOSP}")
execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home" "${REPO}"
  init -u "${MANIFEST_URL}" -b "${BRANCH}" --depth=1 --git-lfs --no-clone-bundle
  WORKING_DIRECTORY "${AOSP}" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "sync_sources.cmake: repo init failed (${rc})")
endif()

file(MAKE_DIRECTORY "${AOSP}/.repo/local_manifests")
file(COPY "${LOCAL_MANIFEST}" DESTINATION "${AOSP}/.repo/local_manifests")

# repo refuses to check out over local changes.  Restore every project, not
# only the patched ones.  This is best effort: a git-lfs project can fail its
# checkout when the smudge is skipped.  The sync below removes the remaining
# dirty projects.
execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
  "GIT_LFS_SKIP_SMUDGE=1" "${REPO}" forall -c "git checkout -- .; git clean -fdq"
  WORKING_DIRECTORY "${AOSP}")

set(sync_jobs ${JOBS})
if(sync_jobs GREATER 8)
  set(sync_jobs 8)
endif()

set(full_sync "${LINEAGEOS_GIT}")
if(bootstrap)
  set(full_sync ON)
endif()

set(projects "")
if(MESA_GIT)
  list(APPEND projects external/mesa3d-rpi)
endif()

if(NOT full_sync AND projects STREQUAL "")
  message(STATUS "sync_sources: the network sync is enabled but no project is selected")
  file(WRITE "${STAMP}" "no project selected\n")
  return()
endif()

foreach(attempt RANGE 1 3)
  if(full_sync)
    execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
      "GIT_LFS_SKIP_SMUDGE=1" "${REPO}"
      sync -c -j${sync_jobs} --force-sync --force-checkout --force-remove-dirty
      --no-clone-bundle --no-tags --retry-fetches=5
      WORKING_DIRECTORY "${AOSP}" RESULT_VARIABLE rc)
  else()
    execute_process(COMMAND "${CMAKE_COMMAND}" -E env "HOME=${DEPS}/home"
      "GIT_LFS_SKIP_SMUDGE=1" "${REPO}"
      sync -c -j${sync_jobs} --force-sync --force-checkout --force-remove-dirty
      --no-clone-bundle --no-tags --retry-fetches=5 ${projects}
      WORKING_DIRECTORY "${AOSP}" RESULT_VARIABLE rc)
  endif()
  if(rc EQUAL 0)
    break()
  endif()
  if(attempt EQUAL 3)
    message(FATAL_ERROR "sync_sources.cmake: repo sync failed after 3 attempts")
  endif()
  execute_process(COMMAND sleep 15)
endforeach()

file(WRITE "${STAMP}" "synced\n")
