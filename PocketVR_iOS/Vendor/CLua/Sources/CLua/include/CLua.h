#ifndef POCKETVR_CLUA_H
#define POCKETVR_CLUA_H

#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
#include <stddef.h>

static inline lua_State *pvr_lua_newstate(void) {
    lua_State *L = luaL_newstate();
    if (L) {
        luaL_openlibs(L);
    }
    return L;
}

static inline void pvr_lua_close(lua_State *L) {
    if (L) lua_close(L);
}

static inline int pvr_lua_loadbuffer(lua_State *L, const char *buf, size_t sz, const char *name) {
    return luaL_loadbufferx(L, buf, sz, name, NULL);
}

static inline int pvr_lua_pcall(lua_State *L, int nargs, int nresults) {
    return lua_pcallk(L, nargs, nresults, 0, 0, NULL);
}

static inline void pvr_lua_pop(lua_State *L, int n) {
    lua_settop(L, -(n) - 1);
}

static inline int pvr_lua_isnil(lua_State *L, int idx) {
    return lua_type(L, idx) == LUA_TNIL || lua_type(L, idx) == LUA_TNONE;
}

static inline int pvr_lua_istable(lua_State *L, int idx) {
    return lua_type(L, idx) == LUA_TTABLE;
}

static inline int pvr_lua_isfunction(lua_State *L, int idx) {
    return lua_type(L, idx) == LUA_TFUNCTION;
}

static inline int pvr_lua_isboolean(lua_State *L, int idx) {
    return lua_type(L, idx) == LUA_TBOOLEAN;
}

static inline double pvr_lua_tonumber(lua_State *L, int idx) {
    return lua_tonumberx(L, idx, NULL);
}

static inline long long pvr_lua_tointeger(lua_State *L, int idx) {
    return (long long)lua_tointegerx(L, idx, NULL);
}

static inline const char *pvr_lua_tostring(lua_State *L, int idx) {
    return lua_tolstring(L, idx, NULL);
}

static inline void pvr_lua_newtable(lua_State *L) {
    lua_createtable(L, 0, 8);
}

static inline void pvr_lua_pushcfunction(lua_State *L, lua_CFunction fn) {
    lua_pushcclosure(L, fn, 0);
}

static inline int pvr_lua_rawlen(lua_State *L, int idx) {
    return (int)lua_rawlen(L, idx);
}

static inline void pvr_lua_sethook_count(lua_State *L, lua_Hook func, int count) {
    if (func) {
        lua_sethook(L, func, LUA_MASKCOUNT, count);
    } else {
        lua_sethook(L, NULL, 0, 0);
    }
}

static inline void pvr_lua_set_registry_ptr(lua_State *L, const char *key, void *ptr) {
    lua_pushlightuserdata(L, ptr);
    lua_setfield(L, LUA_REGISTRYINDEX, key);
}

static inline void *pvr_lua_get_registry_ptr(lua_State *L, const char *key) {
    lua_getfield(L, LUA_REGISTRYINDEX, key);
    void *p = lua_touserdata(L, -1);
    lua_settop(L, -2);
    return p;
}

#endif
