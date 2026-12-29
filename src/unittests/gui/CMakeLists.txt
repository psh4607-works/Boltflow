# SPDX-FileCopyrightText: (C) 2025 Deskflow Developers
# SPDX-License-Identifier: MIT

add_subdirectory(config)
add_subdirectory(core)

if(APPLE)
  if(MAC_PERSONAL_BUILD)
    create_test(
      NAME DisplayArrangementTests
      DEPENDS gui
      SOURCE DisplayArrangementTests.cpp
      WORKING_DIRECTORY "${CMAKE_BINARY_DIR}/src/lib/gui"
    )
    target_include_directories(DisplayArrangementTests PRIVATE ../../lib/gui)
  endif()
  create_test(
    NAME AppIconTests
    DEPENDS gui
    SOURCE AppIconTests.cpp
    WORKING_DIRECTORY "${CMAKE_BINARY_DIR}/src/lib/gui"
  )
  target_sources(AppIconTests PRIVATE ../../apps/res/deskflow.qrc)
  if(MAC_PERSONAL_BUILD)
    target_sources(AppIconTests PRIVATE ../../apps/res/boltflow.qrc)
  endif()
endif()

create_test(
  NAME LoggerTests
  DEPENDS gui
  SOURCE LoggerTests.cpp
  WORKING_DIRECTORY "${CMAKE_BINARY_DIR}/src/lib/gui"
)
