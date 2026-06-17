# 1. Giới thiệu
Repo này lưu lại bài thực hành về Linux Network Namespace, veth pair, routing và iptables NAT trong chủ đề Network DC và OpenStack Neutron.

**Neutron** quản lý các tài nguyên mạng như Network, Subnet, Port, Router, trong đó router trong **Neutron** cung cấp dịch vụ Layer 3 như routing và NAT, và **L3 agent** quản lý router thông qua namespace.

Bài lab mô phỏng một phần cơ chế hoạt động của **OpenStack Neutron L3 Router** bằng các công cụ Linux cơ bản. Thay vì triển khai OpenStack thật, bài thực hành sử dụng **3 Linux network namespace** để mô phỏng các môi trường mạng độc lập, sau đó kết nối chúng bằng **veth pair** và cấu hình một **namespace** trung gian đóng vai trò router.

---
# 2. Mục tiêu bài thực hành
Bài thực hành cần hoàn thành **4 yêu cầu chính**:

1. Tạo 3 Linux network namespace riêng biệt.
2. Kết nối các namespace với nhau bằng veth pairs.
3. Cấu hình ns-router hoạt động như một router, thực hiện định tuyến và NAT.
4. Đảm bảo ns-a và ns-b giao tiếp được với nhau qua ns-router.

---
# 3. Mô hình triển khai 
Mô hình logic của bài thực hành:
![topology](/assets/diagrams/topology-1.png)

Trong đó:
- **ns-a** : namespace giả lập VM / tenant network A.
- **ns-b** : namespace giả lập VM / mạng phía ngoài hoặc subnet B.
- **ns-router** : namespace giả lập **qrouter** của Neutron.

Mỗi **network namespace** có network stack riêng: interface riêng, routing table riêng, firewall/iptables riêng. **veth pair** sẽ đóng vai trò như **“dây mạng ảo”** nối các
namespace.

---
# 4. Mô hình IP dùng trong bài
Bài thực hành sử dụng 2 subnet:
- Subnet A: 10.10.1.0/24
- Subnet B: 10.10.2.0/24

Bảng địa chỉ IP:
| Namespace | Interface | IP address  | Vai trò |
|-----------|-----------|-------------|----------|
| `ns-a` | `eth0` | `10.10.1.2/24` | Host thuộc subnet A |
| `ns-router` | `r-a` | `10.10.1.1/24` | Gateway phía subnet A |
| `ns-router` | `r-b` | `10.10.2.1/24` | Gateway phía subnet B |
| `ns-b` | `eth0` | `10.10.2.2/24` | Host thuộc subnet B |

Mô hình:
![topology](/assets/diagrams/topology-2.png)

Trong mô hình này, **r-b** được xem là interface phía ngoài của router. **NAT MASQUERADE** được cấu hình cho traffic từ subnet 10.10.1.0/24 đi ra interface **r-b**.

---
# 5. Môi trường thực hành
Bài lab được thực hiện trong VM Ubuntu chạy trên Virtual Machine Manager.

Cấu hình VM đề xuất:
- **VM name**: neutron-ns-lab
- **OS**: Ubuntu Server 24.04 LTS
- **RAM**: 2GB hoặc 4GB
- **CPU**: 2 vCPU
- **Disk**: 15GB - 20GB
- **Network**: default NAT

![vm-config](/assets/screenshots/01-vm-config.png)

Các lệnh namespace, veth, route và iptables được chạy bên trong **VM Ubuntu**, không chạy trực tiếp trên host WSL.

Kiểm tra các công cụ cần thiết:
```bash
command -v ip
command -v iptables
command -v ping
```

Nếu thiếu công cụ, cài các gói tối thiểu sau:
```bash
sudo apt update
sudo apt install -y iproute2 iptables iputils-ping
```

---
# 6. Tạo 3 network namespace
Tạo 3 namespace:
```bash
sudo ip netns add ns-a
sudo ip netns add ns-b
sudo ip netns add ns-router
```

Kiểm tra lại các namespace vừa tạo:
```bash
ip netns list
```

![namespace-list](/assets/screenshots/02-namespace-list.png)

Network namespace tạo ra một môi trường mạng độc lập. Mỗi namespace có interface, bảng định tuyến và iptables rules riêng.

Tiếp theo, bật loopback cho từng namespace, đảm bảo một số test và service nội bộ dùng loopback sẽ hoạt động đúng:
```bash
sudo ip -n ns-a link set lo up
sudo ip -n ns-b link set lo up
sudo ip -n ns-router link set lo up
```

Kiểm tra kết quả đảm bảo interface `lo` có trạng thái `<LOOPBACK,UP,LOWER UP>`:
```bash
sudo ip -n ns-a link show lo
sudo ip -n ns-b link show lo
sudo ip -n ns-router link show lo
```

![loopback-up](/assets/screenshots/03-loopback-up.png)

---
# 7. Tạo veth pairs
**veth pair** là cầu nối ảo giữa hai namespace. Một đầu đặt trong namespace này, đầu còn lại đặt trong namespace kia.

```bash
# Tạo cặp nối ns-a với ns-router
sudo ip link add veth-a type veth peer name veth-ra

# Tạo cặp nối ns-router với ns-b
sudo ip link add veth-b type veth peer name veth-rb
```

Kiểm tra trước khi đưa vào namespace:
```bash
ip link show type veth
```

![veth-pairs](/assets/screenshots/04-veth-pairs.png)

Tiếp theo, đưa từng đầu veth vào namespace tương ứng:
```bash
# veth-a nåm trong ns-a
sudo ip link set veth-a netns ns-a

# veth-ra nåm trong ns-router
sudo ip link set veth-ra netns ns-router

# veth-b nåm trong ns-b
sudo ip link set veth-b netns ns-b

# veth-rb nåm trong ns-router
sudo ip link set veth-rb netns ns-router
```

Kiểm tra:
```bash
sudo ip -n ns-a link
sudo ip -n ns-router link
sudo ip -n ns-b link
```

![interface-link](/assets/screenshots/05-interface-ip.png)

Đảm bảo trên terminal:
- **ns-a** : có veth-a
- **ns-router** : có veth-ra và veth-rb
- **ns-b** : có veth-b

Trong bài thực hành, các interface hoàn toàn có thể được đổi tên lại với mục đích dễ hiểu và dễ quản lý.
```bash
# eth0 (ns-a) là interface của ns-a
sudo ip -n ns-a link set veth-a name eth0

# eth0 (ns-b) là interface của ns-b
sudo ip -n ns-b link set veth-b name eth0

# r-a (ns-router) là cổng router nối về ns-a

sudo ip -n ns-router link set veth-ra name r-a

# r-b (ns-router) là cổng router nối về ns-b
sudo ip -n ns-router link set veth-rb name r-b
```

Kiểm tra:
```bash
sudo ip -n ns-a -br link
sudo ip -n ns-router -br link
sudo ip -n ns-b -br link
```

![interface-rename](/assets/screenshots/06-interface-rename.png)

---
# 8. Cấu hình các interface
Đầu tiên, gán địa chỉ IP cho các interface để các namespace có thể giao tiếp được với nhau. **ns-router** có 2 địa chỉ IP vì nó đứng giữa 2 subnet.

```bash
sudo ip -n ns-a addr add 10.10.1.2/24 dev eth0
sudo ip -n ns-router addr add 10.10.1.1/24 dev r-a
sudo ip -n ns-router addr add 10.10.2.1/24 dev r-b
sudo ip -n ns-b addr add 10.10.2.2/24 dev eth0
```

Kiểm tra lại cấu hình:
```bash
sudo ip -n ns-a addr show eth0
sudo ip -n ns-router addr show r-a
sudo ip -n ns-router addr show r-b
sudo ip -n ns-b addr show eth0
```

![add-interface-IP](/assets/screenshots/07-add-interface-ip.png)

Đảm bảo rằng:
- ns-a eth0: 10.10.1.2/24
- ns-router r-a: 10.10.1.1/24
- ns-router r-b: 10.10.2.1/24
- ns-b eth0: 10.10.2.2/24

Sau bước trên, **bật** các interface lên, đảm bảo các interface có trạng thái **UP** để truyền được packet. Bước này tương đương **“cắm dây và bật card mạng”**

```bash
sudo ip -n ns-a link set eth0 up
sudo ip -n ns-router link set r-a up
sudo ip -n ns-router link set r-b up
sudo ip -n ns-b link set eth0 up
```

Kiểm tra:
```bash
sudo ip -n ns-a -br link
sudo ip -n ns-router -br link
sudo ip -n ns-b -br link
```

![interface-up](/assets/screenshots/08-interface-up.png)

Đảm bảo các interface **eth0**, **r-a**, **r-b** ở trạng thái `UP`.

Kiểm tra kết nối tới gateway từng phía:

```bash
sudo ip netns exec ns-a ping -c 2 10.10.1.1
sudo ip netns exec ns-b ping -c 2 10.10.2.1
```

Nếu ping gateway thành công, hai cặp veth đã hoạt động đúng.

---
# 9. Cấu hình default route
Trước khi thêm route, thử ping từ `ns-a` sang `ns-b`:

```bash
sudo ip netns exec ns-a ping -c 2 10.10.2.2
```

![network-unreachable](/assets/screenshots/09-network-unreachable.png)

Kết quả hiện fail: **Network is unreachable**.

Nếu không có route, `ns-a` chỉ biết mạng 10.10.1.0/24, không biết đi tới
10.10.2.0/24 như thế nào. **Default route** làm cho `ns-a` và `ns-b` gửi gói tin khác
subnet về ns-router.

Xem bảng route hiện tại:

```bash
sudo ip netns exec ns-a ip route
sudo ip netns exec ns-b ip route
```

![routing-table-1](/assets/screenshots/10-routing-table-1.png)

Qua terminal, hiện tại mới có route connected subnet, chưa có default route.

Trên `ns-a`, để mọi traffic ra ngoài subnet 10.10.1.0/24 đi qua router 10.10.1.1:
```bash
sudo ip -n ns-a route add default via 10.10.1.1
```

Trên `ns-b`, để mọi traffic ra ngoài subnet 10.10.2.0/24 đi qua router 10.10.2.1:
```bash
sudo ip -n ns-b route add default via 10.10.2.1
```

- `ns-a` muốn đi ra ngoài 10.10.1.0/24 thì gửi về gateway 10.10.1.1
- `ns-b` muốn đi ra ngoài 10.10.2.0/24 thì gửi về gateway 10.10.2.1

Kiểm tra bảng định tuyến:
```bash
sudo ip netns exec ns-a ip route
sudo ip netns exec ns-router ip route
sudo ip netns exec ns-b ip route
```

![routing-table-2](/assets/screenshots/11-routing-table-2.png)

---
# 10. Bật IP forwarding trong ns-router
Hiện tại các namespace đều đã có **default route**. Thử ping lại:
```bash
sudo ip netns exec ns-a ping -c 2 10.10.2.2
```

Kiểm tra **forwarding** trong router:
```bash
sudo ip netns exec ns-router sysctl net.ipv4.ip_forward
```

![ping-failed](/assets/screenshots/12-ping-failed.png)

Kết quả vẫn fail, đó là vì `ns-router` chưa được bật forwarding.

`net.ipv4.ip_forward = 0` cho biết rằng Linux chưa cho phép `ns-router` chuyển tiếp packet giữa `r-a` và `r-b`.

Thực hiện **bật IP forwarding** trong `ns-router`:
```bash
sudo ip netns exec ns-router sysctl -w net.ipv4.ip_forward=1
```

Kiểm tra:
```bash
sudo ip netns exec ns-router sysctl net.ipv4.ip_forward
```

![ip-forwarding](/assets/screenshots/13-ip-forwarding.png)

`ns-router` có hai interface, nhưng Linux chỉ hoạt động như router khi bật IPv4 forwarding.

---
# 11. Cấu hình iptables FORWARD trong ns-router
**IP forwarding** bật ở kernel là điều kiện cần, còn **iptables FORWARD** quyết định gói có được đi qua router hay không. Iptables là công cụ cấu hình netfilter trong Linux kernel để lọc NAT và điều khiển traffic.

Đặt mặc định chain **FORWARD** là `DROP` để chứng minh ta chủ động cho phép
forward:

```bash
sudo ip netns exec ns-router iptables -P FORWARD DROP

# Cho phép forward từ ns-a sang ns-b:
sudo ip netns exec ns-router iptables -A FORWARD -i r-a -o r-b -j ACCEPT

# Cho phép forward từ ns-b sang ns-a:
sudo ip netns exec ns-router iptables -A FORWARD -i r-b -o r-a -j ACCEPT
```

Ý nghĩa:
- `-i r-a -o r-b`: packet đi vào router từ phía `ns-a` và ra phía `ns-b`.
- `-i r-b -o r-a`: packet đi vào router từ phía `ns-b` và ra phía `ns-a`.
- `-j ACCEPT`: cho phép chuyển tiếp.

Kiểm tra:
```bash
sudo ip netns exec ns-router iptables -L FORWARD -n -v
```

![iptables-forwarding](/assets/screenshots/14-iptables-forwarding.png)

Kiểm tra routing trước NAT:
```bash
sudo ip netns exec ns-a ping -c 3 10.10.2.2
sudo ip netns exec ns-b ping -c 3 10.10.1.2
```

![ping-success](/assets/screenshots/15-ping-success.png)

Đến đây `ns-a` và `ns-b` đã thông nhau qua `ns-router` bằng routing thường.

---
# 12. Cấu hình NAT MASQUERADE trong ns-router
Bài thực hành NAT một phía: mô hình này coi `ns-a` là mạng private/tenant, `ns-b` là phía outside external. Trong Neutron, Router Gateway SNAT dùng **MASQUERADE** hoặc **SNAT** cố định để VM ra ngoài qua IP gateway của router. SNAT cho phép instance không có floating IP giao tiếp ra external endpoint thông qua router, nhưng bên ngoài không chủ động truy cập ngược vào instance theo kiểu
đó.

Nếu không có bước NAT: `ns-a` và `ns-b` vẫn ping được do đã có route, nhưng bài chưa chứng minh được phần NAT/MASQUERADE mà đề yêu cầu.

Thực hiện:
```bash
sudo ip netns exec ns-router iptables -t nat -A POSTROUTING \ 
    -s 10.10.1.0/24 -o r-b -j MASQUERADE
```

Ý nghĩa:
- `-t nat`: dùng bảng NAT.
- `-A POSTROUTING`: thêm rule ở giai đoạn sau khi route xong, trước khi packet rời router.
- `-s 10.10.1.0/24`: áp dụng cho traffic từ ns-a.
- `-o r-b`: chỉ NAT khi packet đi ra cổng r-b.
- `-j MASQUERADE`: đổi source IP thành IP của interface đi ra.

Kiểm tra bảng NAT:
```bash
sudo ip netns exec ns-router iptables -t nat -L POSTROUTING -n -v
```

![nat-masquerade](/assets/screenshots/16-nat-masquerade.png)

Kiểm tra ping từ `ns-a` sang `ns-b`:
```bash
sudo ip netns exec ns-a ping -c 3 10.10.2.2
```

Xem counter lại:
```bash
sudo ip netns exec ns-router iptables -t nat -L POSTROUTING -n -v
```

![nat-masquerade-counter](/assets/screenshots/17-nat-masquerade-counter.png)

Dựa vào kết quả trên terminal, cột `pkts` và `bytes` của rule MASQUERADE tăng lên. Điều đó chứng minh traffic từ ns-a đi ra r-b đã đi qua NAT.

---
# 13. Dọn môi trường sau khi thực hành
Xóa namespace thì các veth nằm trong namespace cũng bị xóa theo, môi trường trở lại sạch.

```bash
sudo ip netns del ns-a
sudo ip netns del ns-b
sudo ip netns del ns-router
```

![cleanup](/assets/screenshots/18-cleanup.png)

---
# Kết luận
Bài lab đã mô phỏng thành công cơ chế router ảo trong OpenStack Neutron bằng Linux network namespace. Ba namespace `ns-a`, `ns-b` và `ns-router` được tạo độc lập, sau đó được kết nối bằng hai cặp veth pair. Namespace `ns-router` được cấu hình địa chỉ IP ở hai subnet, bật **IP forwarding** và thiết lập các luật **iptables FORWARD** để hoạt động như một router trung gian.

Kết quả kiểm tra cho thấy ns-a và ns-b có thể giao tiếp qua ns-router. Ngoài ra, luật **NAT MASQUERADE** trong bảng nat/POSTROUTING đã được cấu hình để mô phỏng cơ chế SNAT của Neutron router khi traffic từ mạng tenant đi ra phía ngoài. Qua bài lab, có thể hiểu rõ hơn vai trò của network namespace, veth pair, routing, IP forwarding và iptables NAT trong mạng ảo hóa của OpenStack Neutron.

---
# Hướng dẫn chạy lab bằng script
Ngoài cách thực hiện từng lệnh thủ công, repo cung cấp sẵn script để dựng lại toàn bộ mô hình lab một cách nhanh chóng.

## 1. Cấp quyền thực thi cho script
```bash
chmod +x scripts/setup-lab.sh
chmod +x scripts/cleanup-lab.sh
```

## 2. Chạy script dựng lab
```bash
./scripts/setup-lab.sh
```

Script này sẽ tự động thực hiện các bước chính:
- Xóa namespace cũ nếu đã tồn tại.
- Tạo 3 namespace: `ns-a`, `ns-b`, `ns-router`.
- Tạo 2 cặp veth pair.
- Đưa các đầu veth vào namespace tương ứng.
- Đổi tên interface thành `eth0`, `r-a`, `r-b`.
- Gán địa chỉ IP cho từng interface.
- Bật các interface lên.
- Cấu hình default route cho `ns-a` và `ns-b`.
- Bật IP forwarding trong `ns-router`.
- Cấu hình iptables FORWARD rules.
- Cấu hình NAT MASQUERADE cho traffic từ `ns-a` đi ra phía `r-b`.

## 3. Kiểm tra kết quả sau khi chạy script
Sau khi chạy script, kiểm tra danh sách namespace:
```bash
ip netns list
```

Kiểm tra bảng định tuyến:
```bash
sudo ip netns exec ns-a ip route
sudo ip netns exec ns-router ip route
sudo ip netns exec ns-b ip route
```

Kiểm tra iptables FORWARD:
```bash
sudo ip netns exec ns-router iptables -L FORWARD -n -v
```

Kiểm tra NAT MASQUERADE:
```bash
sudo ip netns exec ns-router iptables -t nat -L POSTROUTING -n -v
```

Kiểm tra kết nối giữa `ns-a` và `ns-b`:
```bash
sudo ip netns exec ns-a ping -c 3 10.10.2.2
sudo ip netns exec ns-b ping -c 3 10.10.1.2
```

Nếu kết quả ping có 0% packet loss, mô hình routing giữa hai namespace đã hoạt động đúng.

## 4. Dọn môi trường lab

Sau khi thực hành xong, có thể xóa toàn bộ namespace bằng script:
```bash
./scripts/cleanup-lab.sh
```

Khi namespace bị xóa, các interface veth nằm trong namespace cũng sẽ bị xóa theo.

## 5. Lưu ý

Các script cần được chạy trong VM Ubuntu dùng cho bài lab, không chạy trực tiếp trên host WSL. Lý do là toàn bộ mô hình network namespace, veth pair, iptables và NAT được xây dựng bên trong môi trường Linux của VM.
---
# Tài liệu tham khảo
[1] Viettel, “Networking DC and OpenStack - VDT 2026”, tài liệu đào tạo nội bộ.

[2] Michael Kerrisk, “network_namespaces(7) — Linux manual page”, man7.org.
https://man7.org/linux/man-pages/man7/network_namespaces.7.html

[3] Michael Kerrisk, “ip-netns(8) — Linux manual page”, man7.org.
https://man7.org/linux/man-pages/man8/ip-netns.8.html

[4] Michael Kerrisk, “veth(4) — Linux manual page”, man7.org.
https://man7.org/linux/man-pages/man4/veth.4.html

[5] Michael Kerrisk, “iptables(8) — Linux manual page”, man7.org.
https://man7.org/linux/man-pages/man8/iptables.8.html

[6] OpenStack Documentation, “Network namespaces”, OpenStack Neutron documentation.
https://docs.openstack.org/neutron/queens/admin/intro-network-namespaces.html

[7] OpenStack Documentation, “High Availability using VRRP (L3HA) with Linux Bridge”, OpenStack Networking Guide.
https://docs.openstack.org/liberty/networking-guide/scenario-l3ha-lb.html

[8] Red Hat Documentation, “Networking Guide”, Red Hat OpenStack Platform.
https://docs.redhat.com/en/documentation/red_hat_openstack_platform/