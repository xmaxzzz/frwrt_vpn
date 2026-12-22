#!/bin/sh
# Установка на плату. Запускать из распакованного архива:  sh install.sh
# Сеть НЕ переключает — это делает отдельная команда `vpnbridge apply`.
set -e
cd "$(dirname "$0")"
F=files; [ -d ../webform ] && W=../webform || W=webform

[ "$(id -u)" = 0 ] && [ -x /etc/init.d/nikki ] || { echo "Нужны root и установленный nikki"; exit 1; }
[ -f SHA256SUMS ] && { sha256sum -c SHA256SUMS >/dev/null || { echo "Архив повреждён"; exit 1; }; }

echo "1/4 файлы"
mkdir -p /etc/nikki/naive /root/vpnbridge-backup; chmod 700 /root/vpnbridge-backup
cp $F/usr/sbin/vpnbridge /usr/sbin/vpnbridge; chmod 755 /usr/sbin/vpnbridge
for i in vpnbridge naive-nodes; do cp $F/etc/init.d/$i /etc/init.d/$i; chmod 755 /etc/init.d/$i; done
[ -f /etc/config/vpnbridge ] || cp $F/etc/config/vpnbridge /etc/config/vpnbridge
for i in /usr/sbin/vpnbridge /etc/init.d/vpnbridge /etc/init.d/naive-nodes /etc/nikki/naive; do
	grep -qxF "$i" /etc/sysupgrade.conf 2>/dev/null || echo "$i" >>/etc/sysupgrade.conf
done

echo "2/4 Avahi"
if [ ! -x /usr/sbin/avahi-daemon ]; then
	apk add --allow-untrusted --no-network apk/*.apk >/tmp/vpnbridge-apk.log 2>&1 ||
	apk add --allow-untrusted apk/*.apk >>/tmp/vpnbridge-apk.log 2>&1 ||
	echo "   не установился (см. /tmp/vpnbridge-apk.log) — без него не будет имени mihomo.local"
fi

echo "3/4 ядро mihomo и naive"
if [ -f bin/naive ]; then
	/etc/init.d/naive-nodes stop >/dev/null 2>&1 || true
	cp bin/naive /usr/bin/naive.new; chmod 755 /usr/bin/naive.new
	if /usr/bin/naive.new --version; then mv /usr/bin/naive.new /usr/bin/naive; else rm -f /usr/bin/naive.new; echo "   naive не запускается, пропускаю"; fi
fi
/etc/init.d/naive-nodes enable
# трафик naive не должен попадать обратно в перехват (петля)
i=0; ok=0
while uci -q get "nikki.@router_access_control[$i]" >/dev/null; do
	a="nikki.@router_access_control[$i]"
	if [ "$(uci -q get $a.proxy)" = 0 ] && uci -q get $a.user | grep -qw nobody && uci -q get $a.user | grep -qw dnsmasq; then
		uci -q del_list $a.cgroup=services/naive-nodes || true
		uci add_list $a.cgroup=services/naive-nodes; uci set $a.enabled=1; uci commit nikki; ok=1; break
	fi
	i=$((i + 1))
done
[ $ok = 1 ] || { echo "   в nikki изменён список исключений роутера (нет dnsmasq/nobody) — верните стандартный"; exit 1; }
if [ -f bin/mihomo ]; then vpnbridge install-core "$PWD/bin/mihomo"; fi

echo "4/4 веб-форма"
if [ -f /www-addnode/cgi-bin/addnode ]; then
	[ -d /root/vpnbridge-backup/webform ] || cp -a /www-addnode /root/vpnbridge-backup/webform
	cp $W/addnode /www-addnode/cgi-bin/addnode; chmod 755 /www-addnode/cgi-bin/addnode
	cp $W/index.html /www-addnode/index.html
else
	echo "   форма на плате не найдена, пропускаю"
fi

echo; vpnbridge preflight && echo "Готово. Сеть пока прежняя. Переключить на мост:  vpnbridge apply"
