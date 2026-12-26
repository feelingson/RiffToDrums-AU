#pragma once
#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <utility>

namespace rtd {
struct Clock {
    std::atomic<double> bpm{0}, beat{0};
    std::atomic<int> meter{0};
    static_assert(std::atomic<double>::is_always_lock_free);
    static_assert(std::atomic<int>::is_always_lock_free);
};
struct State {
    static constexpr int limit = 2 * 1024 * 1024;
    std::atomic<bool> dirty{false};
    std::mutex guard;
    std::string json;
    std::uint64_t revision = 0;
    void restore(const char* bytes, int size) {
        if (!bytes || size <= 0 || size > limit) return;
        std::scoped_lock lock(guard);
        json.assign(bytes, static_cast<size_t>(size));
        ++revision;
    }
    bool commit(std::uint64_t generation, std::string data) {
        if (data.empty() || data.size() > limit) return false;
        std::scoped_lock lock(guard);
        if (generation != revision || data == json) return false;
        json = std::move(data);
        dirty.store(true);
        return true;
    }
};
using View = std::shared_ptr<void>;
View create(const char* html, int size, std::shared_ptr<State>);
void tick(void*, const Clock&);
void hide(void*);
}
