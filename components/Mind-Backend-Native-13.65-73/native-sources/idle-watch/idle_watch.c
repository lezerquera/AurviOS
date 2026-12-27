/* Capsule Senses: input-idle events only; never subscribes to keyboard/pointer data. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <wayland-client.h>
#include "idle-protocol.h"
static struct wl_display *display;
static struct wl_seat *seat;
static struct ext_idle_notifier_v1 *manager;
static uint32_t seat_id, manager_id;
static int lost;
static void global(void *data, struct wl_registry *r, uint32_t id,
                   const char *interface, uint32_t version) {
    (void)data;
    if (!seat && strcmp(interface, "wl_seat") == 0) {
        seat = wl_registry_bind(r, id, &wl_seat_interface, 1);
        seat_id = id;
    }
    if (!manager && strcmp(interface, "ext_idle_notifier_v1") == 0 && version >= 2) {
        manager = wl_registry_bind(r, id, &ext_idle_notifier_v1_interface, 2);
        manager_id = id;
    }
}
static void removed(void *data, struct wl_registry *r, uint32_t id) {
    (void)data; (void)r;
    if (id == seat_id || id == manager_id) lost = 1;
}
static const struct wl_registry_listener registry_listener = {global, removed};
static void idled(void *data, struct ext_idle_notification_v1 *n) {
    (void)data; (void)n; puts("IDLE");
}
static void resumed(void *data, struct ext_idle_notification_v1 *n) {
    (void)data; (void)n; puts("RESUMED");
}
static const struct ext_idle_notification_v1_listener listener = {idled, resumed};
int main(int argc, char **argv) {
    char *end = NULL;
    if (argc != 2) return 2;
    unsigned long timeout = strtoul(argv[1], &end, 10);
    if (!end || *end || timeout < 1000 || timeout > 86400000) return 2;
    setvbuf(stdout, NULL, _IOLBF, 0);
    display = wl_display_connect(NULL);
    if (!display) return 3;
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    if (wl_display_roundtrip(display) < 0 || !seat || !manager || lost) return 4;
    struct ext_idle_notification_v1 *notification =
        ext_idle_notifier_v1_get_input_idle_notification(manager, (uint32_t)timeout, seat);
    ext_idle_notification_v1_add_listener(notification, &listener, NULL);
    if (wl_display_flush(display) < 0) return 5;
    printf("READY %u\n", seat_id);
    while (!lost && wl_display_dispatch(display) >= 0) {}
    wl_display_disconnect(display);
    return 6;
}
