# The mods' toolchain: tandem's own (cmake/clang-cl-msvc.cmake), plus what
# the mods use and the plugin does not: clang's own headers (simdjson
# includes <bmiintrin.h>; the unwrapped clang does not find them), the SDK's
# WinRT headers (<wrl/client.h>), resource scripts that include the SDK's
# headers (llvm-rc preprocesses with the clang beside clang-cl, which
# tools/deps.sh puts on PATH) and MASM (llvm-ml).
include("${CMAKE_CURRENT_LIST_DIR}/../../cmake/clang-cl-msvc.cmake")

if(NOT DEFINED ENV{TANDEM_CLANG_RESOURCE_DIR})
  message(FATAL_ERROR "TANDEM_CLANG_RESOURCE_DIR is not set: re-enter the devenv shell")
endif()
list(APPEND _includes "${XWIN}/sdk/include/winrt")
set(_cflags " /clang:-resource-dir=\"$ENV{TANDEM_CLANG_RESOURCE_DIR}\"")
# Code written against MSVC's optimizer: keep its null checks, `if (this)`
# included (RED4ext.SDK's RenderObject.hpp), as cl does. (clang-cl already
# leaves type-based aliasing off, as cl.)
string(APPEND _cflags " /clang:-fno-delete-null-pointer-checks")
# A release is public: no path of the machine that built it in the DLLs.
# __FILE__ (asserts, RED4ext's error boxes) is relative to the checkout or
# the sysroot, and each DLL names its PDB by file name alone (below).
get_filename_component(_root "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
string(APPEND _cflags " /clang:-ffile-prefix-map=${_root}/=" " /clang:-ffile-prefix-map=${XWIN}/=xwin/")
set(_rcflags "")
foreach(dir IN LISTS _includes)
  string(APPEND _cflags " /imsvc \"${dir}\"")
  string(APPEND _rcflags " /I \"${dir}\"")
endforeach()
set(CMAKE_C_FLAGS_INIT "${_cflags}")
set(CMAKE_CXX_FLAGS_INIT "${_cflags}")
set(CMAKE_RC_FLAGS_INIT "${_rcflags}")

# The static C++ library (libcpmt.lib) asks the linker for "Advapi32.lib",
# a case xwin's SDK does not have: a link to it.
set(_libcase "${CMAKE_BINARY_DIR}/xwin-case")
file(MAKE_DIRECTORY "${_libcase}")
file(CREATE_LINK "${XWIN}/sdk/lib/um/x86_64/advapi32.lib" "${_libcase}/Advapi32.lib" SYMBOLIC)
foreach(kind EXE SHARED MODULE)
  string(APPEND CMAKE_${kind}_LINKER_FLAGS_INIT " /libpath:\"${_libcase}\" /pdbaltpath:%_PDB%")
endforeach()

set(CMAKE_ASM_MASM_COMPILER "$ENV{TANDEM_LLVM_BIN}/llvm-ml")
set(CMAKE_ASM_MASM_FLAGS_INIT "-m64")
