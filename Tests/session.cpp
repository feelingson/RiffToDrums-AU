#include "../Source/Session.h"
#include <cassert>
int main() {
    rtd::State s;
    assert(s.commit(0, "first"));
    assert(!s.commit(0, "first"));
    s.restore("host",4);
    assert(!s.commit(0,"stale"));
    assert(s.json == "host");
    assert(s.commit(1,"current"));
    s.restore(nullptr,0);
    assert(!s.commit(1,std::string(rtd::State::limit+1,'x')));
    assert(s.json=="current");
}
