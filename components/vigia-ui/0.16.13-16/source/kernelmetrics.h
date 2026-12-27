#pragma once
#include <map>
#include <string>
#include <chrono>
namespace capsule {
using Metrics=std::map<std::string,double>;
struct Counters { unsigned long long a=0,b=0; };
class KernelMetrics {
 using Clock=std::chrono::steady_clock;
 std::map<std::string,Counters> previous;
 Clock::time_point last{};
public:
 void reset(){previous.clear();last={};}
 Metrics sample();
 static bool owns(const std::string& key);
 static Metrics memory(const std::string& input);
 static Metrics root(unsigned long long blocks,unsigned long long free,unsigned long long available,unsigned long long size);
 static bool delta(Counters old,Counters now,double& a,double& b);
};
}
