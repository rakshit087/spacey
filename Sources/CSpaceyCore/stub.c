// Fallback used only when core/target/universal/libspacey_core.a has not been built yet
// (Package.swift defines SPACEY_CORE_STUB then). It lets the Swift app compile and run against
// fixed sample data. Real builds link the Rust library: run scripts/build-core.sh.
#ifdef SPACEY_CORE_STUB
#include "spacey_core.h"
#include <stdlib.h>
#include <string.h>

static char *dup(const char *s) { char *r = malloc(strlen(s) + 1); strcpy(r, s); return r; }

int32_t spacey_init(const char *state_dir) { (void)state_dir; return 0; }
char *spacey_get_state(void) {
    return dup("{\"ok\":{\"lifetime_bytes\":0,\"total_cleans\":0,\"history\":[]}}");
}
char *spacey_scan(spacey_progress_cb progress, void *ctx) {
    if (progress) progress("{\"category\":\"Caches\",\"categories_done\":0,\"categories_total\":1,\"bytes_found\":0}", ctx);
    return dup("{\"ok\":{\"dry_run\":true,\"freed_bytes\":1048576,\"items_removed\":1,\"categories\":[{\"name\":\"Caches\",\"bytes\":1048576,\"item_count\":1,\"items\":[{\"path\":\"/tmp/spacey-stub\",\"bytes\":1048576}]}],\"warnings\":[]}}");
}
char *spacey_clean(const char *exclusions_json, spacey_progress_cb progress, void *ctx) {
    (void)exclusions_json; (void)progress; (void)ctx;
    return dup("{\"error\":\"stub core: build the Rust library with scripts/build-core.sh\"}");
}
void spacey_cancel(void) {}
const char *spacey_core_version(void) { return "stub"; }
void spacey_string_free(char *s) { free(s); }
#endif
