# Two memory leaks in media_kit_video 2.0.1, both measured on Windows. The plugin
# is built from corrected copies of the two files at fault; the package itself is
# left alone. If a newer version changes these lines the build stops here: check
# whether it still needs the fix, and delete the part that it does not.

# Replaces OLD with NEW in the variable named VAR.
function(media_kit_video_replace VAR OLD NEW)
  string(FIND "${${VAR}}" "${OLD}" AT)
  if(AT EQUAL -1)
    message(FATAL_ERROR "media_kit_video changed, see windows/media_kit_video_fixes.cmake. Not found:\n${OLD}")
  endif()
  string(REPLACE "${OLD}" "${NEW}" FIXED "${${VAR}}")
  set(${VAR} "${FIXED}" PARENT_SCOPE)
endfunction()

# Builds the plugin with CONTENT in place of its own FILE.
function(media_kit_video_build_with FILE CONTENT)
  set(FIXED "${CMAKE_BINARY_DIR}/mediahub-media-kit/${FILE}")
  file(CONFIGURE OUTPUT "${FIXED}" CONTENT "${CONTENT}" @ONLY)
  get_target_property(SOURCES media_kit_video_plugin SOURCES)
  string(REPLACE "." "\\." PATTERN "${FILE}")
  list(TRANSFORM SOURCES REPLACE "^${PATTERN}$" "${FIXED}")
  if(NOT FIXED IN_LIST SOURCES)
    message(FATAL_ERROR "media_kit_video lists its sources differently: ${SOURCES}")
  endif()
  set_target_properties(media_kit_video_plugin PROPERTIES SOURCES "${SOURCES}")
endfunction()

get_target_property(MEDIA_KIT_VIDEO_DIR media_kit_video_plugin SOURCE_DIR)
target_include_directories(media_kit_video_plugin PRIVATE "${MEDIA_KIT_VIDEO_DIR}")

# 1. When a video has another size than the one before, the old picture surface is
#    never freed: each is bound to a texture that is then forgotten
#    (media-kit/media-kit#1485). Nothing reads that texture. About 12 MB a video.
file(READ "${MEDIA_KIT_VIDEO_DIR}/angle_surface_manager.cc" CODE)
string(REPLACE "\r\n" "\n" CODE "${CODE}")
media_kit_video_replace(CODE [[
  GLuint t;
  glGenTextures(1, &t);
  glBindTexture(GL_TEXTURE_2D, t);
  eglBindTexImage(display_, surface_, EGL_BACK_BUFFER);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
]] "")
media_kit_video_build_with("angle_surface_manager.cc" "${CODE}")

# 2. mpv times its drawing with OpenGL queries. ANGLE turns those into new Direct3D
#    queries for every picture, and NVIDIA's driver never gives their memory back:
#    about 6 MB for each minute played. mpv only uses them for its statistics page
#    and does without when they are missing, so tell it that they are.
file(READ "${MEDIA_KIT_VIDEO_DIR}/video_output.cc" CODE)
string(REPLACE "\r\n" "\n" CODE "${CODE}")
media_kit_video_replace(CODE [[
#include <algorithm>
]] [[
#include <algorithm>
#include <cstring>
]])
media_kit_video_replace(CODE [[
              return reinterpret_cast<void*>(eglGetProcAddress(name));
]] [[
              return std::strstr(name, "Quer") != nullptr
                         ? nullptr
                         : reinterpret_cast<void*>(eglGetProcAddress(name));
]])
media_kit_video_build_with("video_output.cc" "${CODE}")
