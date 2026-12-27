#include <dbus/dbus.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define DEPTH 8

typedef struct {
    DBusConnection *c;
    DBusMessage *held;
    int late;
} desk_bus;

typedef struct {
    DBusMessage *m;
    DBusMessageIter it[DEPTH];
    int depth;
    int bad;
} desk_msg;

static long long now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (long long)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static desk_msg *wrap(DBusMessage *m, int reading) {
    desk_msg *w = m ? calloc(1, sizeof *w) : NULL;
    if (!w) {
        if (m) dbus_message_unref(m);
        return NULL;
    }
    w->m = m;
    if (reading) dbus_message_iter_init(m, &w->it[0]);
    else dbus_message_iter_init_append(m, &w->it[0]);
    return w;
}

void desk_bus_close(desk_bus *b) {
    if (b->held) dbus_message_unref(b->held);
    dbus_connection_close(b->c);
    dbus_connection_unref(b->c);
    free(b);
}

desk_msg *desk_msg_call(const char *dest, const char *path, const char *iface, const char *member) {
    if (!dbus_validate_path(path, NULL)) return NULL;
    DBusMessage *m = dbus_message_new_method_call(dest, path, iface, member);
    if (m) dbus_message_set_allow_interactive_authorization(m, FALSE);
    return wrap(m, 0);
}

void desk_msg_free(desk_msg *w) {
    while (!w->bad && w->depth > 0 && dbus_message_get_type(w->m) == DBUS_MESSAGE_TYPE_METHOD_CALL &&
           dbus_message_get_serial(w->m) == 0) {
        dbus_message_iter_abandon_container(&w->it[w->depth - 1], &w->it[w->depth]);
        w->depth--;
    }
    dbus_message_unref(w->m);
    free(w);
}

void desk_put_text(desk_msg *w, int type, const char *p, size_t n) {
    char *v = w->bad || (n > 0 && memchr(p, 0, n)) ? NULL : calloc(1, n + 1);
    if (!v) {
        w->bad = 1;
        return;
    }
    if (n > 0) memcpy(v, p, n);
    int good = type == DBUS_TYPE_OBJECT_PATH ? dbus_validate_path(v, NULL) : dbus_validate_utf8(v, NULL);
    if (!good || !dbus_message_iter_append_basic(&w->it[w->depth], type, &v)) w->bad = 1;
    free(v);
}

void desk_put_bool(desk_msg *w, int v) {
    dbus_bool_t b = v != 0;
    if (w->bad || !dbus_message_iter_append_basic(&w->it[w->depth], DBUS_TYPE_BOOLEAN, &b)) w->bad = 1;
}

void desk_put_open(desk_msg *w, int type, const char *signature) {
    const char *s = signature[0] ? signature : NULL;
    if (w->bad || w->depth + 1 >= DEPTH ||
        !dbus_message_iter_open_container(&w->it[w->depth], type, s, &w->it[w->depth + 1])) {
        w->bad = 1;
        return;
    }
    w->depth++;
}

void desk_put_close(desk_msg *w) {
    if (w->bad || w->depth == 0) {
        w->bad = 1;
        return;
    }
    if (!dbus_message_iter_close_container(&w->it[w->depth - 1], &w->it[w->depth])) w->bad = 1;
    w->depth--;
}

void desk_put_bytes(desk_msg *w, const unsigned char *p, size_t n) {
    desk_put_open(w, DBUS_TYPE_ARRAY, "y");
    if (!w->bad && n > 0 &&
        !dbus_message_iter_append_fixed_array(&w->it[w->depth], DBUS_TYPE_BYTE, &p, (int)n)) w->bad = 1;
    desk_put_close(w);
}

int desk_kind(desk_msg *w) { return dbus_message_iter_get_arg_type(&w->it[w->depth]); }

void desk_skip(desk_msg *w) { dbus_message_iter_next(&w->it[w->depth]); }

int desk_enter(desk_msg *w) {
    int t = desk_kind(w);
    int container = t == DBUS_TYPE_ARRAY || t == DBUS_TYPE_STRUCT || t == DBUS_TYPE_VARIANT || t == DBUS_TYPE_DICT_ENTRY;
    if (!container || w->depth + 1 >= DEPTH) return 0;
    dbus_message_iter_recurse(&w->it[w->depth], &w->it[w->depth + 1]);
    w->depth++;
    return 1;
}

void desk_leave(desk_msg *w) {
    if (w->depth > 0) w->depth--;
}

static const void *bytes_at(desk_msg *w, size_t *n) {
    int t = desk_kind(w);
    *n = 0;
    if (t == DBUS_TYPE_STRING || t == DBUS_TYPE_OBJECT_PATH) {
        const char *s = NULL;
        dbus_message_iter_get_basic(&w->it[w->depth], &s);
        *n = strlen(s);
        return s;
    }
    if (t == DBUS_TYPE_ARRAY && dbus_message_iter_get_element_type(&w->it[w->depth]) == DBUS_TYPE_BYTE) {
        DBusMessageIter in;
        const unsigned char *p = NULL;
        int len = 0;
        dbus_message_iter_recurse(&w->it[w->depth], &in);
        dbus_message_iter_get_fixed_array(&in, &p, &len);
        *n = (size_t)len;
        return p;
    }
    return NULL;
}

size_t desk_size(desk_msg *w) {
    size_t n;
    bytes_at(w, &n);
    return n;
}

void desk_copy(desk_msg *w, unsigned char *out, size_t room) {
    size_t n;
    const void *p = bytes_at(w, &n);
    if (p && n > 0 && n <= room) memcpy(out, p, n);
}

int desk_truth(desk_msg *w) {
    dbus_bool_t b = FALSE;
    if (desk_kind(w) != DBUS_TYPE_BOOLEAN) return -1;
    dbus_message_iter_get_basic(&w->it[w->depth], &b);
    return b ? 1 : 0;
}

static DBusMessage *next_message(desk_bus *b, long long until) {
    for (;;) {
        DBusMessage *m = dbus_connection_pop_message(b->c);
        if (m) return m;
        long long left = until - now_ms();
        b->late = left <= 0;
        if (b->late || !dbus_connection_get_is_connected(b->c)) return NULL;
        dbus_connection_read_write(b->c, (int)left);
    }
}

desk_msg *desk_bus_call(desk_bus *b, desk_msg *w, int timeout_ms) {
    long long until = now_ms() + timeout_ms;
    dbus_uint32_t serial = 0;
    b->late = 0;
    if (w->bad || w->depth != 0 || !dbus_connection_send(b->c, w->m, &serial)) return NULL;
    for (;;) {
        DBusMessage *m = next_message(b, until);
        if (!m) return NULL;
        int type = dbus_message_get_type(m);
        if (dbus_message_get_reply_serial(m) == serial) {
            if (type == DBUS_MESSAGE_TYPE_METHOD_RETURN) return wrap(m, 1);
            if (type == DBUS_MESSAGE_TYPE_ERROR) {
                b->late = dbus_message_is_error(m, DBUS_ERROR_NO_REPLY);
                dbus_message_unref(m);
                return NULL;
            }
        }
        if (type == DBUS_MESSAGE_TYPE_SIGNAL && dbus_message_has_member(m, "Completed")) {
            if (b->held) dbus_message_unref(b->held);
            b->held = m;
        } else {
            dbus_message_unref(m);
        }
    }
}

int desk_bus_late(desk_bus *b) { return b->late; }

desk_bus *desk_bus_open(const char *address, int timeout_ms, int *late) {
    *late = 0;
    dbus_threads_init_default();
    if (strncmp(address, "unix:", 5) != 0 || strchr(address, ';')) return NULL;
    DBusConnection *c = dbus_connection_open_private(address, NULL);
    if (!c) return NULL;
    dbus_connection_set_exit_on_disconnect(c, FALSE);
    desk_bus *b = calloc(1, sizeof *b);
    if (!b) {
        dbus_connection_close(c);
        dbus_connection_unref(c);
        return NULL;
    }
    b->c = c;
    desk_msg *hello = desk_msg_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS, DBUS_INTERFACE_DBUS, "Hello");
    desk_msg *reply = hello ? desk_bus_call(b, hello, timeout_ms) : NULL;
    const char *name = NULL;
    if (reply && desk_kind(reply) == DBUS_TYPE_STRING) dbus_message_iter_get_basic(&reply->it[0], &name);
    int good = name && dbus_bus_set_unique_name(c, name);
    if (hello) desk_msg_free(hello);
    if (reply) desk_msg_free(reply);
    if (good) return b;
    *late = b->late;
    desk_bus_close(b);
    return NULL;
}

desk_msg *desk_bus_signal(desk_bus *b, const char *sender, const char *path, const char *iface,
                          const char *member, int timeout_ms) {
    long long until = now_ms() + timeout_ms;
    DBusMessage *m = b->held;
    b->held = NULL;
    for (; m || (m = next_message(b, until)); m = NULL) {
        if (dbus_message_is_signal(m, iface, member) && dbus_message_has_path(m, path) &&
            dbus_message_has_sender(m, sender)) return wrap(m, 1);
        dbus_message_unref(m);
    }
    return NULL;
}

int desk_bus_claim(desk_bus *b, const char *name, int timeout_ms) {
    dbus_uint32_t flags = DBUS_NAME_FLAG_DO_NOT_QUEUE, got = 0;
    desk_msg *ask = desk_msg_call(DBUS_SERVICE_DBUS, DBUS_PATH_DBUS, DBUS_INTERFACE_DBUS, "RequestName");
    if (!ask) return 0;
    desk_put_text(ask, DBUS_TYPE_STRING, name, strlen(name));
    if (!dbus_message_iter_append_basic(&ask->it[0], DBUS_TYPE_UINT32, &flags)) ask->bad = 1;
    desk_msg *reply = desk_bus_call(b, ask, timeout_ms);
    if (reply && desk_kind(reply) == DBUS_TYPE_UINT32) dbus_message_iter_get_basic(&reply->it[0], &got);
    desk_msg_free(ask);
    if (reply) desk_msg_free(reply);
    return got == DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER;
}

int desk_bus_fd(desk_bus *b) {
    int fd = -1;
    return dbus_connection_get_unix_fd(b->c, &fd) ? fd : -1;
}

int desk_bus_turn(desk_bus *b) {
    if (!dbus_connection_read_write(b->c, 0)) return -1;
    return dbus_connection_has_messages_to_send(b->c) ? 1 : 0;
}

int desk_bus_finish(desk_bus *b, int timeout_ms) {
    long long until = now_ms() + timeout_ms;
    while (dbus_connection_has_messages_to_send(b->c)) {
        long long left = until - now_ms();
        if (left <= 0 || !dbus_connection_read_write(b->c, (int)left)) return 0;
    }
    return 1;
}

desk_msg *desk_bus_next(desk_bus *b) {
    DBusMessage *m = dbus_connection_pop_message(b->c);
    return m ? wrap(m, 1) : NULL;
}

int desk_msg_type(desk_msg *w) { return dbus_message_get_type(w->m); }

int desk_msg_silent(desk_msg *w) { return dbus_message_get_no_reply(w->m); }

size_t desk_msg_part(desk_msg *w, int part, char *out, size_t room) {
    const char *s = part == 0   ? dbus_message_get_path(w->m)
                    : part == 1 ? dbus_message_get_interface(w->m)
                    : part == 2 ? dbus_message_get_member(w->m)
                                : dbus_message_get_signature(w->m);
    size_t n = s ? strlen(s) : 0;
    if (n > 0 && n <= room) memcpy(out, s, n);
    return n;
}

desk_msg *desk_msg_reply(desk_msg *w) { return wrap(dbus_message_new_method_return(w->m), 0); }

desk_msg *desk_msg_refuse(desk_msg *w, const char *name) { return wrap(dbus_message_new_error(w->m, name, NULL), 0); }

desk_msg *desk_msg_announce(const char *path, const char *iface, const char *member) {
    return wrap(dbus_message_new_signal(path, iface, member), 0);
}

int desk_bus_post(desk_bus *b, desk_msg *w) {
    return !w->bad && w->depth == 0 && dbus_connection_send(b->c, w->m, NULL);
}

void desk_put_whole(desk_msg *w, long long v) {
    dbus_int64_t n = v;
    if (w->bad || !dbus_message_iter_append_basic(&w->it[w->depth], DBUS_TYPE_INT64, &n)) w->bad = 1;
}

void desk_put_real(desk_msg *w, double v) {
    if (w->bad || !dbus_message_iter_append_basic(&w->it[w->depth], DBUS_TYPE_DOUBLE, &v)) w->bad = 1;
}

long long desk_whole(desk_msg *w) {
    dbus_int64_t n = 0;
    if (desk_kind(w) == DBUS_TYPE_INT64) dbus_message_iter_get_basic(&w->it[w->depth], &n);
    return n;
}

double desk_real(desk_msg *w) {
    double v = 0;
    if (desk_kind(w) == DBUS_TYPE_DOUBLE) dbus_message_iter_get_basic(&w->it[w->depth], &v);
    return v;
}
