#!/bin/sh
# -*- coding: utf-8 -*-
#
# adddomain.sh
# ---------------------------------------------------------------------------
# Amaç:
#   Mevcut anonmailserver kurulumuna yeni bir alan adı (domain) ekler.
#   Yeni alan adı için DKIM anahtarı üretir, Postfix/OpenDKIM yapılandırma
#   dosyalarına gerekli girişleri ekler ve DNS kayıtlarını yazdırır.
#
# Kullanım:
#   sudo sh adddomain.sh example.com
#
# Yapımcı: anonsec (https://anonsec.tr)
# ---------------------------------------------------------------------------

# Root kontrolü
[ "$(id -u)" -eq 0 ] || { echo "Bu betiği root yetkisiyle çalıştırın."; exit 1; }

# Birinci argüman olarak alan adı alınır
domain="$1"

# Alan adı doğrulaması: boş veya geçersiz karakter içermemeli
case "$domain" in
    ""|*[!a-zA-Z0-9.-]*)
        echo "Geçerli bir alan adı verin. Sadece harf, rakam, tire ve nokta kullanabilirsiniz."
        echo "Kullanım: sudo sh adddomain.sh example.com"
        exit 1
        ;;
esac

subdom="mail"

# Sunucunun birincil mail alan adı (MX hedefi olarak kullanılır)
if [ -f /etc/mailname ]; then
    primary_domain="$(cat /etc/mailname)"
else
    primary_domain="$domain"
fi
maildomain="mail.$primary_domain"

# ---------------------------------------------------------------------------
# 1. Alan adını Postfix'in geçerli adreslerine ekle (mydestination)
# ---------------------------------------------------------------------------
# mydestination satırında yoksa ekle
if ! grep -q "^mydestination.*$domain" /etc/postfix/main.cf; then
    sed -i "s/^mydestination.*/&, $domain/" /etc/postfix/main.cf
    echo "Postfix mydestination'a '$domain' eklendi."
else
    echo "'$domain' zaten mydestination içinde."
fi

# ---------------------------------------------------------------------------
# 2. Yeni alan adı için DKIM anahtarı üret
# ---------------------------------------------------------------------------
mkdir -p "/etc/postfix/dkim/$domain"

if [ ! -f "/etc/postfix/dkim/$domain/$subdom.private" ]; then
    opendkim-genkey -D "/etc/postfix/dkim/$domain" -d "$domain" -s "$subdom"
    chgrp -R opendkim /etc/postfix/dkim/*
    chmod -R g+r /etc/postfix/dkim/*
    echo "DKIM anahtarı üretildi: /etc/postfix/dkim/$domain"
else
    echo "DKIM anahtarı zaten mevcut, atlanıyor."
fi

# ---------------------------------------------------------------------------
# 3. keytable ve signingtable'a giriş ekle (tekrar eklemeden)
# ---------------------------------------------------------------------------
keytable="/etc/postfix/dkim/keytable"
signingtable="/etc/postfix/dkim/signingtable"
loginmaps="/etc/postfix/login_maps.pcre"

grep -q "$domain:$subdom:" "$keytable" 2>/dev/null ||
    echo "$subdom._domainkey.$domain $domain:$subdom:/etc/postfix/dkim/$domain/$subdom.private" >> "$keytable"

grep -q "@$domain " "$signingtable" 2>/dev/null ||
    echo "*@$domain $subdom._domainkey.$domain" >> "$signingtable"

# login_maps.pcre: alan adından gönderim için kimlik doğrulama eşlemesi
escaped_domain="$(echo "$domain" | sed 's/\./\\./g')"
grep -q "@$escaped_domain" "$loginmaps" 2>/dev/null ||
    echo "/^(.*)@${escaped_domain}\$/   \${1}" >> "$loginmaps"

# OpenDKIM ve Postfix'i yeniden yükle
systemctl reload opendkim postfix 2>/dev/null || service opendkim reload && service postfix reload

# ---------------------------------------------------------------------------
# 4. DNS kayıtlarını üret ve yazdır
# ---------------------------------------------------------------------------
if [ ! -f "/etc/postfix/dkim/$domain/$subdom.txt" ]; then
    echo "HATA: DKIM txt dosyası bulunamadı. İşlem durduruluyor."
    exit 1
fi

pval="$(tr -d '\n' <"/etc/postfix/dkim/$domain/$subdom.txt" | sed "s/k=rsa.* \"p=/k=rsa; p=/;s/\"\s*\"//;s/\"\s*).*//" | grep -o 'p=.*')"

dkimentry="$subdom._domainkey.$domain	TXT	v=DKIM1; k=rsa; $pval"
dmarcentry="_dmarc.$domain	TXT	v=DMARC1; p=reject; rua=mailto:dmarc@$domain; fo=1"
spfentry="$domain	TXT	v=spf1 mx a:$maildomain -all"
mxentry="$domain	MX	10	$maildomain	300"

# IPv4 adresini al (varsa SPF'e ekle)
ipv4=$(host "$primary_domain" 2>/dev/null | grep -m1 -Eo '([0-9]+\.){3}[0-9]+')
if [ -n "$ipv4" ]; then
    spfentry="$domain	TXT	v=spf1 mx a:$maildomain ip4:$ipv4 -all"
fi

# Kayıtları dosyaya ekle
out_file="$HOME/dns_anonmailserver_added"
{
    echo "=== $domain için DNS kayıtları ==="
    echo "$dkimentry"
    echo "$dmarcentry"
    echo "$spfentry"
    echo "$mxentry"
} >> "$out_file"

echo ""
echo "=== AŞAĞIDAKİ KAYITLARI DNS TXT/MX KAYITLARINIZA EKLEYİN ==="
echo "$dkimentry"
echo "$dmarcentry"
echo "$spfentry"
echo "$mxentry"
echo ""
echo "Kayıtlar ayrıca $out_file dosyasına da kaydedildi."
echo "Yapımcı: anonsec (https://anonsec.tr)"