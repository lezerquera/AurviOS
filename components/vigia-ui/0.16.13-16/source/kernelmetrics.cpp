#include "kernelmetrics.h"
#include <fstream>
#include <sstream>
#include <filesystem>
#include <sys/statvfs.h>
#include <cmath>
#include <regex>
#include <set>
#include <vector>
namespace fs=std::filesystem;
namespace capsule {
namespace {
std::string read(const fs::path& p){std::ifstream f(p);std::ostringstream s;s<<f.rdbuf();return s.str();}
bool present(const fs::path& p){std::error_code e;return fs::exists(p,e);}
std::vector<fs::path> entries(const fs::path& p){std::vector<fs::path> r;std::error_code e;for(fs::directory_iterator i(p,e),end;!e&&i!=end;i.increment(e))r.push_back(i->path());return r;}
void ratio(Metrics& m,const std::string& p,double used,double total){if(total<0||used<0||used>total)return;m[p+"/used"]=used;m[p+"/total"]=total;if(total>0)m[p+"/usedPercent"]=100*used/total;}
}
bool KernelMetrics::owns(const std::string& k){static const std::regex re(R"(^(cpu/(all|cpu[0-9]+)/usage|memory/physical/(used|total|usedPercent|free|available|cache|buffer)|memory/swap/(used|total|usedPercent)|disk/root/(used|total|usedPercent|available)|disk/all/(read|write)|network/all/(download|upload|totalDownload|totalUpload)|pressure/(cpu|memory|io)/some10Sec)$)");return std::regex_match(k,re);}
Metrics KernelMetrics::memory(const std::string& input){std::map<std::string,double> v;std::istringstream in(input);std::string line;while(std::getline(in,line)){std::istringstream s(line);std::string k,u;double n;if(s>>k>>n>>u&&u=="kB"&&std::isfinite(n)&&n>=0)v[k]=n*1024;}
 Metrics m;auto has=[&](const char*k){return v.count(k)!=0;};
 if(has("MemTotal:")&&has("MemAvailable:")&&v["MemTotal:"]>0&&v["MemAvailable:"]<=v["MemTotal:"]){ratio(m,"memory/physical",v["MemTotal:"]-v["MemAvailable:"],v["MemTotal:"]);m["memory/physical/available"]=v["MemAvailable:"];}
 for(auto p:{std::pair{"MemFree:","free"},std::pair{"Cached:","cache"},std::pair{"Buffers:","buffer"}})if(has(p.first))m[std::string("memory/physical/")+p.second]=v[p.first];
 if(has("SwapTotal:")&&has("SwapFree:")&&v["SwapFree:"]<=v["SwapTotal:"])ratio(m,"memory/swap",v["SwapTotal:"]-v["SwapFree:"],v["SwapTotal:"]);
 return m;
}
Metrics KernelMetrics::root(unsigned long long blocks,unsigned long long free,unsigned long long available,unsigned long long size){Metrics m;if(!blocks||!size||free>blocks||available>free)return m;double used=double(blocks-free)*size, avail=double(available)*size; m["disk/root/used"]=used;m["disk/root/total"]=double(blocks)*size;m["disk/root/available"]=avail;if(used+avail>0)m["disk/root/usedPercent"]=100*used/(used+avail);return m;}
bool KernelMetrics::delta(Counters old,Counters now,double& a,double& b){if(now.a<old.a||now.b<old.b)return false;a=double(now.a-old.a);b=double(now.b-old.b);return true;}
Metrics KernelMetrics::sample(){auto now=Clock::now();double dt=std::chrono::duration<double>(now-last).count();bool interval=last!=Clock::time_point{}&&dt>0&&dt<=6;std::map<std::string,Counters> next;Metrics m=memory(read("/proc/meminfo"));struct statvfs s{};if(!statvfs("/",&s)){auto r=root(s.f_blocks,s.f_bfree,s.f_bavail,s.f_frsize);m.insert(r.begin(),r.end());}
 auto update=[&](const std::string& key,Counters c,double& a,double& b){next[key]=c;auto it=previous.find(key);return interval&&it!=previous.end()&&delta(it->second,c,a,b);};
 std::istringstream cpu(read("/proc/stat"));std::string line;while(std::getline(cpu,line)){std::istringstream ss(line);std::string k;ss>>k;static const std::regex cpuId("cpu[0-9]+");if(k!="cpu"&&!std::regex_match(k,cpuId))break;unsigned long long v[8]{};bool ok=true;for(auto& n:v)if(!(ss>>n)){ok=false;break;}if(!ok)continue;Counters c{v[0]+v[1]+v[2]+v[5]+v[6]+v[7],v[3]+v[4]};double a,b;if(update(k,c,a,b)&&a+b>0)m["cpu/"+(k=="cpu"?std::string("all"):k)+"/usage"]=100*a/(a+b);}
 for(auto k:{"cpu","memory","io"}){std::istringstream p(read(std::string("/proc/pressure/")+k));std::string type,avg;if(p>>type>>avg&&type=="some"&&avg.rfind("avg10=",0)==0){std::istringstream v(avg.substr(6));double n;if(v>>n&&v.eof()&&std::isfinite(n)&&n>=0&&n<=100)m[std::string("pressure/")+k+"/some10Sec"]=n;}}
 // Aggregate only hardware-backed interfaces; excludes loopback, bridges, VPN and virtual interfaces.
 double rx=0,tx=0,dr=0,du=0;bool netAny=false,netRate=true;std::set<std::string> netKeys;
 for(const auto& p:entries("/sys/class/net")){if( !present(p/"device"))continue;Counters c;std::istringstream a(read(p/"statistics/rx_bytes")),b(read(p/"statistics/tx_bytes"));if(!(a>>c.a)||!(b>>c.b)){netRate=false;continue;}netAny=true;rx+=c.a;tx+=c.b;auto key="net:"+p.filename().string();netKeys.insert(key);double x,y;if(update(key,c,x,y)){dr+=x;du+=y;}else netRate=false;}
 for(const auto& kv:previous)if(kv.first.rfind("net:",0)==0&&!netKeys.count(kv.first))netRate=false;
 if(netAny){m["network/all/totalDownload"]=rx;m["network/all/totalUpload"]=tx;if(netRate){m["network/all/download"]=dr/dt;m["network/all/upload"]=du/dt;}}
 // Whole hardware devices only, never their partitions or stacked virtual devices.
 double rd=0,wr=0;bool diskAny=false,diskRate=true;std::set<std::string> diskKeys;
 for(const auto& p:entries("/sys/block")){if( !present(p/"device"))continue;std::istringstream f(read(p/"stat"));unsigned long long v[7]{};bool ok=true;for(auto& n:v)if(!(f>>n)){ok=false;break;}if(!ok){diskRate=false;continue;}diskAny=true;auto key="disk:"+p.filename().string();diskKeys.insert(key);double a,b;if(update(key,{v[2],v[6]},a,b)){rd+=a*512;wr+=b*512;}else diskRate=false;}
 for(const auto& kv:previous)if(kv.first.rfind("disk:",0)==0&&!diskKeys.count(kv.first))diskRate=false;
 if(diskAny&&diskRate){m["disk/all/read"]=rd/dt;m["disk/all/write"]=wr/dt;}
 previous=std::move(next);last=now;return m;
}
}
