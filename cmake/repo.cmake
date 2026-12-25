# The repo launcher.  An explicit REPO-PATH or a host repo (HOST_BUILD=ON)
# overrides the location; otherwise it is fetched once into deps/repo.
# REPO-RELEASE=ON downloads the release launcher; OFF clones git-repo.
set(REPO_BIN "")
if(NOT "${REPO-PATH}" STREQUAL "")
  if(NOT EXISTS "${REPO-PATH}")
    message(FATAL_ERROR "repo.cmake: REPO-PATH does not exist: ${REPO-PATH}")
  endif()
  set(REPO_BIN "${REPO-PATH}")
elseif(HOST_BUILD)
  find_program(LINEAGEOSTV_HOST_REPO repo)
  if(LINEAGEOSTV_HOST_REPO)
    set(REPO_BIN "${LINEAGEOSTV_HOST_REPO}")
  endif()
endif()

if(REPO_BIN STREQUAL "")
  set(REPO_BIN "${LINEAGEOSTV_DEPS}/repo/repo")
  if(NOT EXISTS "${REPO_BIN}")
    get_filename_component(repo_parent "${REPO_BIN}" DIRECTORY)
    file(MAKE_DIRECTORY "${repo_parent}")
    add_custom_command(
      OUTPUT "${REPO_BIN}"
      COMMAND "${CMAKE_COMMAND}" -DOUTPUT=${REPO_BIN} -DRELEASE=${REPO-RELEASE}
              -P "${CMAKE_CURRENT_LIST_DIR}/fetch_repo.cmake"
      COMMENT "Fetching the repo launcher"
      VERBATIM)
  endif()
endif()

add_custom_target(lineageostv_repo DEPENDS "${REPO_BIN}")
