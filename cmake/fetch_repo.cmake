# Fetch the repo launcher.  RELEASE=ON downloads the current release from the
# official bucket; OFF takes the launcher from the latest git-repo source.
if(NOT DEFINED OUTPUT OR NOT DEFINED RELEASE)
  message(FATAL_ERROR "fetch_repo.cmake: OUTPUT and RELEASE are required")
endif()

get_filename_component(dir "${OUTPUT}" DIRECTORY)
get_filename_component(deps_dir "${dir}" DIRECTORY)
set(git_home "${deps_dir}/home")
file(MAKE_DIRECTORY "${dir}" "${git_home}")

if(RELEASE)
  set(download "${OUTPUT}.download")
  file(DOWNLOAD "https://storage.googleapis.com/git-repo-downloads/repo" "${download}"
       TLS_VERIFY ON STATUS status)
  list(GET status 0 code)
  if(NOT code EQUAL 0)
    list(GET status 1 reason)
    file(REMOVE "${download}")
    message(FATAL_ERROR "fetch_repo.cmake: ${reason}")
  endif()
  file(MAKE_DIRECTORY "${dir}")
  file(RENAME "${download}" "${OUTPUT}")
else()
  set(source "${OUTPUT}.src")
  file(REMOVE_RECURSE "${source}")
  execute_process(
    COMMAND "${CMAKE_COMMAND}" -E env "HOME=${git_home}"
            git clone --depth=1 https://gerrit.googlesource.com/git-repo "${source}"
    RESULT_VARIABLE rc)
  if(NOT rc EQUAL 0)
    message(FATAL_ERROR "fetch_repo.cmake: cannot clone git-repo (${rc})")
  endif()
  if(NOT EXISTS "${source}/repo")
    message(FATAL_ERROR "fetch_repo.cmake: the git-repo clone has no repo launcher")
  endif()
  file(COPY_FILE "${source}/repo" "${OUTPUT}")
  file(REMOVE_RECURSE "${source}")
endif()

file(READ "${OUTPUT}" first LIMIT 64)
if(NOT first MATCHES "python")
  message(FATAL_ERROR "fetch_repo.cmake: the downloaded file is not repo")
endif()
execute_process(COMMAND chmod 755 "${OUTPUT}" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "fetch_repo.cmake: cannot make ${OUTPUT} executable")
endif()
