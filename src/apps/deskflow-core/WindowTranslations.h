// SPDX-License-Identifier: GPL-2.0-only WITH LicenseRef-OpenSSL-Exception
#pragma once

#ifdef __cplusplus
extern "C" {
#endif

// Copy the result before the next lookup on this thread.
const char *boltflowTranslate(const char *context, const char *source);

#ifdef __cplusplus
}
#endif
