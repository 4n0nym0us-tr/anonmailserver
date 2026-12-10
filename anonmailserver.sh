#!/bin/sh
# -*- coding: utf-8 -*-
#
# anonmailserver.sh
# ---------------------------------------------------------------------------
# Amaç:
#   Bu betik, Debian/Ubuntu tabanlı bir sunucuya tam özellikli, modern bir
#   e-posta sunucusu kurar. Postfix (gönderme/alma), Dovecot (IMAP/POP3),
#   SpamAssassin (spam filtresi), OpenDKIM (e-posta doğrulama), Certbot
#   (SSL sertifikası) ve fail2ban (güvenlik) bileşenlerini otomatik olarak
#   yapılandırır.
#
# Yapımcı:
#   anonsec  (https://anonsec.tr)
#
# Kullanım:
#   sudo sh anonmailserver.sh
#
#   Betiği çalıştırmadan önce:
#     1. Debian veya Ubuntu sunucunuzun statik bir IP adresi olmalı.
#     2. Alan adınız (örn. example.com) en azından A/AAAA kayıtlarıyla
#        sunucunuzun IP adresine işaret etmeli.
#     3. (İsteğe bağlı) mail.example.com alt alan adı da IP'ye işaret etmeli.
#
# Notlar (kurulum sırasında):
#   - Postfix kurulumunda "Internet Site" seçeneğini seçin ve TLD'yi
#     (mail. öneki olmadan, örn. example.com) girin.
#
# Notlar (kurulumdan sonra):
#   - Betik sonunda DNS kayıtları verilecektir. Bunlardan biri her kurulum
#     için benzersiz olarak üretilir ve makinenizde oluşturulur.
#
# Lisans: GPL-3.0
# ---------------------------------------------------------------------------

# Güvenlik: dosya oluşturma izinlerini makul bir varsayılanla ayarla
# (umask 0022 -> dosyalar 644, dizinler 755)
umask 0022

# ---------------------------------------------------------------------------
# Kurulum öncesi yapılandırma (isterseniz burayı düzenleyin)
# ---------------------------------------------------------------------------

# Kurulacak paketler (Postfix, Dovecot, SpamAssassin, OpenDKIM, fail2ban, vb.)
install_packages="postfix postfix-pcre dovecot-imapd dovecot-pop3d dovecot-sieve opendkim opendkim-tools spamassassin spamc net-tools fail2ban bind9-host"

# Mail alt alan adı (varsayılan: mail). MAIL_SUBDOM ortam değişkeni ile
# geçersiz kılınabilir.
subdom=${MAIL_SUBDOM:-mail}

# Kendinden imzalı sertifika kullanılsın mı? (yes/no)
# "yes" seçilirse OpenDKIM ve Certbot atlanır, 100 yıl geçerli
# kendinden imzalı bir sertifika üretilir. Yalnızca yerel/ağ içi
# kullanım veya VPN üzerinden özel mesajlaşma için uygundur.
selfsigned="no"

# Zayıf (suboptimal) şifreleme algoritmalarına izin verilsin mi? (yes/no)
allow_suboptimal_ciphers="yes"

# Posta kutusu biçimi: maildir veya sdbox
mailbox_format="maildir"

# Etkinleştirilecek protokoller (imap pop3)
allowed_protocols=" imap pop3 "

# Sertifika oluştururken config dosyası kullanılsın mı? (yes/no)
use_cert_config="no"
country_name=""              # Ülke kodu: TR, US, DE, ...
state_or_province_name=""   # İl/Eyalet
organization_name=""        # Kurum adı
common_name="$(hostname -f)"

# ---------------------------------------------------------------------------
# Yardımcı fonksiyonlar
# ---------------------------------------------------------------------------

# Renkli çıktı için yardımcılar
kirmizi() { printf "\033[0;31m%s\033[0m\n" "$*"; }
yesil()   { printf "\033[0;32m%s\033[0m\n" "$*"; }
mavi()    { printf "\033[0;34m%s\033[0m\n" "$*"; }
sari()    { printf "\033[0;33m%s\033[0m\n" "$*"; }

# Hata ile çık
hata_ile_cik() {
    kirmizi "HATA: $*"
    exit 1
}

# Root kontrolü
[ "$(id -u)" -eq 0 ] || hata_ile_cik "Bu betiği root yetkisiyle çalıştırın (sudo sh anonmailserver.sh)."

# İşletim sistemi kontrolü (Debian/Ubuntu)
if [ -f /etc/os-release ]; then
    . /etc/os-release
    case "$ID" in
        debian|ubuntu) ;;
        *) sari "Uyarı: Bu betik Debian/Ubuntu için tasarlanmıştır. Tespit edilen: $ID. Devam ediliyor..." ;;
    esac
else
    sari "Uyarı: /etc/os-release bulunamadı. Debian/Ubuntu varsayılıyor."
fi

# Yardım
if [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
    cat <<YARDIM
Kullanım: sudo sh anonmailserver.sh

Debian/Ubuntu sunucuya tam özellikli e-posta sunucusu kurar.

Ortam değişkenleri:
  MAIL_SUBDOM   Mail alt alan adı (varsayılan: mail)

Yapılandırma için betiğin üst kısmındaki değişkenleri düzenleyin:
  selfsigned, allow_suboptimal_ciphers, mailbox_format, allowed_protocols,
  use_cert_config, country_name, state_or_province_name, organization_name

Yapımcı: anonsec (https://anonsec.tr)
YARDIM
    exit 0
fi

# ---------------------------------------------------------------------------
# 1. Servisleri durdur ve eski paketleri temizle
# ---------------------------------------------------------------------------
echo "Dovecot ve Postfix durduruluyor..."
systemctl -q stop dovecot 2>/dev/null
systemctl -q stop postfix 2>/dev/null

echo "Eski yapılandırma dosyaları temizleniyor..."
apt-get purge ?config-files -y $install_packages 2>/dev/null

echo "Gerekli paketler kuruluyor..."
apt-get update
apt-get install -y $install_packages

# ---------------------------------------------------------------------------
# 2. Alan adı ve temel değişkenler
# ---------------------------------------------------------------------------
# /etc/mailname dosyasından birincil alan adını oku (Postfix kurulumunda
# girilen TLD). Örn: example.com
domain="$(cat /etc/mailname)"
maildomain="$subdom.$domain"          # örn: mail.example.com
certdir="/etc/letsencrypt/live/$maildomain"

# Kullanıcı tarafından özelleştirilebilen sertifika config dosyası
if [ "$use_cert_config" = "yes" ]; then
    echo "[req]
default_bit = 4096
distinguished_name = req_distinguished_name
prompt = no

[req_distinguished_name]
countryName             = $country_name
stateOrProvinceName     = $state_or_province_name
organizationName        = $organization_name
commonName              = $common_name " > "$certdir/certconfig.conf"
fi

# ---------------------------------------------------------------------------
# 3. DNS kayıtlarını ön kontrol et
# ---------------------------------------------------------------------------
echo "DNS kayıtları kontrol ediliyor..."
ipv4=$(host "$domain" | grep -m1 -Eo '([0-9]+\.){3}[0-9]+')
if [ -z "$ipv4" ]; then
    kirmizi "Lütfen alan adınızın ($domain) sunucunuzun IPv4 adresine işaret ettiğinden emin olun."
    exit 1
fi

# IPv6 isteğe bağlıdır; yoksa uyarı verilir ve SPF kaydında ip6 kısmı atlanır
ipv6=$(host "$domain" | grep "IPv6" | awk '{print $NF}')
if [ -z "$ipv6" ]; then
    sari "Uyarı: $domain için IPv6 (AAAA) kaydı bulunamadı. IPv6 olmadan devam ediliyor."
    ipv6=""
fi

# ---------------------------------------------------------------------------
# 4. Gerekli mail portlarını aç
# ---------------------------------------------------------------------------
echo "Güvenlik duvarında mail portları açılıyor..."
for port in 80 993 465 25 587 110 995; do
    ufw allow "$port" 2>/dev/null
done

# ---------------------------------------------------------------------------
# 5. SSL sertifikası (kendinden imzalı veya Let's Encrypt/Certbot)
# ---------------------------------------------------------------------------
if [ "$selfsigned" = "yes" ]; then
    echo "Kendinden imzalı sertifika üretiliyor (100 yıl geçerli, 4096 bit RSA)..."
    rm -f "$certdir/privkey.pem" "$certdir/csr.pem" "$certdir/fullchain.pem"
    mkdir -p "$certdir"
    openssl genrsa -out "$certdir/privkey.pem" 4096

    if [ "$use_cert_config" = "yes" ]; then
        openssl req -new -key "$certdir/privkey.pem" -out "$certdir/csr.pem" -config "$certdir/certconfig.conf"
    else
        openssl req -new -key "$certdir/privkey.pem" -out "$certdir/csr.pem"
    fi
    openssl req -x509 -days 36500 -key "$certdir/privkey.pem" -in "$certdir/csr.pem" -out "$certdir/fullchain.pem"
else
    # Certbot ile Let's Encrypt sertifikası al
    ufw allow 80 2>/dev/null

    [ ! -d "$certdir" ] &&
        possiblecert="$(certbot certificates 2>/dev/null | grep "Domains:\.* \(\*\.$domain\|$maildomain\)\(\s\|$\)" -A 2 | awk '/Certificate Path/ {print $3}' | head -n1)" &&
        certdir="${possiblecert%/*}"

    [ ! -d "$certdir" ] &&
        certdir="/etc/letsencrypt/live/$maildomain" &&
        case "$(netstat -tulpn | grep ":80\s")" in
        *nginx*)
            apt install -y python3-certbot-nginx
            certbot -d "$maildomain" certonly --nginx --register-unsafely-without-email --agree-tos
            ;;
        *apache*)
            apt install -y python3-certbot-apache
            certbot -d "$maildomain" certonly --apache --register-unsafely-without-email --agree-tos
            ;;
        *)
            apt install -y python3-certbot
            certbot -d "$maildomain" certonly --standalone --register-unsafely-without-email --agree-tos
            ;;
        esac
fi

# Sertifika dosyalarının varlığını doğrula
[ ! -f "$certdir/fullchain.pem" ] && hata_ile_cik "SSL sertifikası bulunamadı veya kurulamadı."
[ ! -f "$certdir/privkey.pem" ] && hata_ile_cik "SSL sertifikası bulunamadı veya kurulamadı."
if [ "$selfsigned" != "yes" ]; then
    [ ! -f "$certdir/cert.pem" ] && hata_ile_cik "SSL sertifikası bulunamadı veya kurulamadı."
fi
[ ! -d "$certdir" ] && hata_ile_cik "SSL sertifikası bulunamadı veya kurulamadı."

# ---------------------------------------------------------------------------
# 6. Postfix yapılandırması (main.cf)
# ---------------------------------------------------------------------------
echo "Postfix main.cf yapılandırılıyor..."

# Alan adı ve ana bilgisayar adı ayarları
postconf -e "myhostname = $maildomain"
postconf -e "mail_name = $domain"        # smtpd_banner için
postconf -e "mydomain = $domain"
postconf -e 'mydestination = $myhostname, $mydomain, mail, localhost.localdomain, localhost, localhost.$mydomain'

# Sertifika dosyalarını Let's Encrypt konumlarına göre ayarla
postconf -e "smtpd_tls_key_file=$certdir/privkey.pem"
postconf -e "smtpd_tls_cert_file=$certdir/fullchain.pem"
if [ "$selfsigned" != "yes" ]; then
    postconf -e "smtp_tls_CAfile=$certdir/cert.pem"
fi

# TLS: etkinleştir ama zorunlu kılma (diğer sunucularla teslimat sorunları olur)
postconf -e 'smtpd_tls_security_level = may'
postconf -e 'smtp_tls_security_level = may'

# Kimlik doğrulama için TLS zorunlu
postconf -e 'smtpd_tls_auth_only = yes'

# Güvensiz ve eski şifreleme protokollerini devre dışı bırak
postconf -e 'smtpd_tls_mandatory_protocols = !SSLv2, !SSLv3, !TLSv1, !TLSv1.1'
postconf -e 'smtp_tls_mandatory_protocols = !SSLv2, !SSLv3, !TLSv1, !TLSv1.1'
postconf -e 'smtpd_tls_protocols = !SSLv2, !SSLv3, !TLSv1, !TLSv1.1'
postconf -e 'smtp_tls_protocols = !SSLv2, !SSLv3, !TLSv1, !TLSv1.1'

# Zayıf şifreleme algoritmalarını hariç tut (isteğe bağlı)
if [ "$allow_suboptimal_ciphers" = "no" ]; then
    postconf -e 'tls_preempt_cipherlist = yes'
    postconf -e 'smtpd_tls_exclude_ciphers = aNULL, LOW, EXP, MEDIUM, ADH, AECDH, MD5, DSS, ECDSA, CAMELLIA128, 3DES, CAMELLIA256, RSA+AES, eNULL'
fi

# Kimlik doğrulama için Dovecot kullan
postconf -e 'smtpd_sasl_auth_enable = yes'
postconf -e 'smtpd_sasl_type = dovecot'
postconf -e 'smtpd_sasl_path = private/auth'

# Gönderen/alıcı/kargo kısıtlamaları
postconf -e "smtpd_sender_login_maps = pcre:/etc/postfix/login_maps.pcre"
postconf -e 'smtpd_sender_restrictions = reject_sender_login_mismatch, permit_sasl_authenticated, permit_mynetworks, reject_unknown_reverse_client_hostname, reject_unknown_sender_domain'
postconf -e 'smtpd_recipient_restrictions = permit_sasl_authenticated, permit_mynetworks, reject_unauth_destination, reject_unknown_recipient_domain'
postconf -e 'smtpd_relay_restrictions = permit_sasl_authenticated, reject_unauth_destination'
postconf -e 'smtpd_helo_required = yes'
postconf -e 'smtpd_helo_restrictions = permit_mynetworks, permit_sasl_authenticated, reject_invalid_helo_hostname, reject_non_fqdn_helo_hostname, reject_unknown_helo_hostname'

# Posta kutusu konumu (maildir için sondaki / önemli)
postconf -e 'home_mailbox = Mail/Inbox/'

# Gönderilen e-postalardaki "Received From:" başlığını kaldır (IP sızıntısını önle)
postconf -e "header_checks = regexp:/etc/postfix/header_checks"
echo "/^Received:.*/     IGNORE
/^X-Originating-IP:/    IGNORE" >> /etc/postfix/header_checks

# Gönderen giriş haritası: yerel alan adından mail göndermek için
# o kullanıcı olarak kimlik doğrulaması gerekir
echo "/^(.*)@$(sh -c "echo $domain | sed 's/\./\\\./'")$/   \${1}" > /etc/postfix/login_maps.pcre

# ---------------------------------------------------------------------------
# 7. Postfix master.cf yapılandırması
# ---------------------------------------------------------------------------
echo "Postfix master.cf yapılandırılıyor..."

# Eski submission/smtp satırlarını temizle
sed -i '/^\s*-o/d;/^\s*submission/d;/^\s*smtp/d' /etc/postfix/master.cf

cat >> /etc/postfix/master.cf <<EOF
smtp unix - - n - - smtp
smtp inet n - y - - smtpd
  -o content_filter=spamassassin
submission inet n       -       y       -       -       smtpd
  -o syslog_name=postfix/submission
  -o smtpd_tls_security_level=encrypt
  -o smtpd_tls_auth_only=yes
  -o smtpd_enforce_tls=yes
  -o smtpd_client_restrictions=permit_sasl_authenticated,reject
  -o smtpd_sender_restrictions=reject_sender_login_mismatch
  -o smtpd_sender_login_maps=pcre:/etc/postfix/login_maps.pcre
  -o smtpd_recipient_restrictions=permit_sasl_authenticated,reject_unauth_destination
smtps     inet  n       -       y       -       -       smtpd
  -o syslog_name=postfix/smtps
  -o smtpd_tls_wrappermode=yes
  -o smtpd_sasl_auth_enable=yes
spamassassin unix -     n       n       -       -       pipe
  user=debian-spamd argv=/usr/bin/spamc -f -e /usr/sbin/sendmail -oi -f \${sender} \${recipient}
EOF

# ---------------------------------------------------------------------------
# 8. Dovecot yapılandırması
# ---------------------------------------------------------------------------
# Dovecot'un /etc/dovecot/conf.d/ altındaki birçok config dosyası var; bunları
# tek tek düzenlemek yerine /etc/dovecot/dovecot.conf dosyasını baştan
# yazıyoruz. Orijinal yedek: /usr/share/dovecot
echo "Dovecot yapılandırılıyor..."
mv /etc/dovecot/dovecot.conf /etc/dovecot/dovecot.backup.conf 2>/dev/null

cat > /etc/dovecot/dovecot.conf <<EOF
# Dovecot yapılandırma dosyası
# Yer tutucular:
#   %u -> kullanıcı adı
#   %n -> name@domain.tld içindeki name kısmı
#   %d -> domain
#   %h -> kullanıcının ev dizini

ssl = required
ssl_cert = <$certdir/fullchain.pem
ssl_key = <$certdir/privkey.pem
ssl_min_protocol = TLSv1.2
ssl_cipher_list = 'EECDH+ECDSA+AESGCM:EECDH+aRSA+AESGCM:EECDH+ECDSA+SHA256:EECDH+aRSA+SHA256:EECDH+ECDSA+SHA384:EECDH+ECDSA+SHA256:EECDH+aRSA+SHA384:EDH+aRSA+AESGCM:EDH+aRSA+SHA256:EDH+aRSA:EECDH:!aNULL:!eNULL:!MEDIUM:!LOW:!3DES:!MD5:!EXP:!PSK:!SRP:!DSS:!RC4:!SEED'
ssl_prefer_server_ciphers = yes
ssl_dh = </usr/share/dovecot/dh.pem
auth_mechanisms = plain login
auth_username_format = %n

protocols = \$protocols $allowed_protocols

# Kullanıcıları /etc/passwd'den oku
userdb {
    driver = passwd
}
# Şifreleri PAM ile doğrula
passdb {
    driver = pam
}

# Her kullanıcının postası ~/Mail altında, gelen kutusu ~/Mail/Inbox
mail_location = $mailbox_format:~/Mail:INBOX=~/Mail/Inbox:LAYOUT=fs
namespace inbox {
    inbox = yes
    mailbox Drafts {
        special_use = \\Drafts
        auto = subscribe
    }
    mailbox Junk {
        special_use = \\Junk
        auto = subscribe
        autoexpunge = 30d
    }
    mailbox Sent {
        special_use = \\Sent
        auto = subscribe
    }
    mailbox Trash {
        special_use = \\Trash
    }
    mailbox Archive {
        special_use = \\Archive
    }
}

# Postfix'in Dovecot kimlik doğrulamasını kullanabilmesi için soket
service auth {
  unix_listener /var/spool/postfix/private/auth {
    mode = 0660
    user = postfix
    group = postfix
  }
}

protocol lda {
  mail_plugins = \$mail_plugins sieve
}

protocol lmtp {
  mail_plugins = \$mail_plugins sieve
}

protocol pop3 {
  pop3_uidl_format = %08Xu%08Xv
  pop3_no_flag_updates = yes
}

plugin {
    sieve = ~/.dovecot.sieve
    sieve_default = /var/lib/dovecot/sieve/default.sieve
    sieve_dir = ~/.sieve
    sieve_global_dir = /var/lib/dovecot/sieve/
}
EOF

# Eski Dovecot sürümlerinde ssl_dh satırını kaldır
case "$(dovecot --version)" in
    1|2.1*|2.2*) sed -i '/^ssl_dh/d' /etc/dovecot/dovecot.conf ;;
esac

mkdir -p /var/lib/dovecot/sieve/

# Spam filtresi: spam olarak işaretlenenleri Junk klasörüne taşı
cat > /var/lib/dovecot/sieve/default.sieve <<'EOF'
require ["fileinto", "mailbox"];
if header :contains "X-Spam-Flag" "YES"
{
    fileinto "Junk";
}
EOF

# vmail kullanıcısını oluştur (yoksa)
grep -q '^vmail:' /etc/passwd || useradd vmail
chown -R vmail:vmail /var/lib/dovecot
sievec /var/lib/dovecot/sieve/default.sieve

echo "Kullanıcı kimlik doğrulaması hazırlanıyor..."
grep -q nullok /etc/pam.d/dovecot ||
cat >> /etc/pam.d/dovecot <<'EOF'
auth    required        pam_unix.so nullok
account required        pam_unix.so
EOF

# ---------------------------------------------------------------------------
# 9. OpenDKIM (e-posta doğrulama)
# ---------------------------------------------------------------------------
# Google gibi büyük servisler tanımadıkları ve doğrulanmamış adreslerden
# gelen e-postaları spam olarak reddeder. OpenDKIM e-postalarınızı
# doğrular ve bu sorunu çözer.

echo "OpenDKIM anahtarları üretiliyor..."
mkdir -p "/etc/postfix/dkim/$domain"
opendkim-genkey -D "/etc/postfix/dkim/$domain" -d "$domain" -s "$subdom"
chgrp -R opendkim /etc/postfix/dkim/*
chmod -R g+r /etc/postfix/dkim/*

echo "OpenDKIM yapılandırılıyor..."
grep -q "$domain" /etc/postfix/dkim/keytable 2>/dev/null ||
    echo "$subdom._domainkey.$domain $domain:$subdom:/etc/postfix/dkim/$domain/$subdom.private" >> /etc/postfix/dkim/keytable

grep -q "$domain" /etc/postfix/dkim/signingtable 2>/dev/null ||
    echo "*@$domain $subdom._domainkey.$domain" >> /etc/postfix/dkim/signingtable

grep -q '127.0.0.1' /etc/postfix/dkim/trustedhosts 2>/dev/null ||
    printf '127.0.0.1\n10.1.0.0/16\n' >> /etc/postfix/dkim/trustedhosts

# opendkim.conf'a kaynak ekle
grep -q '^KeyTable' /etc/opendkim.conf 2>/dev/null ||
    printf 'KeyTable file:/etc/postfix/dkim/keytable\nSigningTable refile:/etc/postfix/dkim/signingtable\nInternalHosts refile:/etc/postfix/dkim/trustedhosts\n' >> /etc/opendkim.conf

sed -i '/^#Canonicalization/s/simple/relaxed\/simple/' /etc/opendkim.conf
sed -i '/^#Canonicalization/s/^#//' /etc/opendkim.conf

sed -i '/Socket/s/^#*/#/' /etc/opendkim.conf
grep -q '^Socket\s*inet:12301@localhost' /etc/opendkim.conf || echo 'Socket inet:12301@localhost' >> /etc/opendkim.conf

# OpenDKIM daemon ayarları
sed -i '/^SOCKET/d' /etc/default/opendkim && echo "SOCKET=\"inet:12301@localhost\"" >> /etc/default/opendkim

# Postfix'i OpenDKIM ile bağla
echo "Postfix OpenDKIM ayarlarıyla yapılandırılıyor..."
postconf -e 'smtpd_sasl_security_options = noanonymous, noplaintext'
postconf -e 'smtpd_sasl_tls_security_options = noanonymous'
postconf -e "myhostname = $maildomain"
postconf -e 'milter_default_action = accept'
postconf -e 'milter_protocol = 6'
postconf -e 'smtpd_milters = inet:localhost:12301'
postconf -e 'non_smtpd_milters = inet:localhost:12301'
postconf -e 'mailbox_command = /usr/lib/dovecot/deliver'

# SMTP smuggling koruması
postconf -e 'smtpd_forbid_bare_newline = normalize'
postconf -e 'smtpd_forbid_bare_newline_exclusions = $mynetworks'

# OpenDKIM PID dosyası sorunu için düzeltme
/lib/opendkim/opendkim.service.generate 2>/dev/null
systemctl daemon-reload

# ---------------------------------------------------------------------------
# 10. fail2ban güvenlik yapılandırması
# ---------------------------------------------------------------------------
[ ! -f /etc/fail2ban/jail.d/anonmailserver.local ] && cat > /etc/fail2ban/jail.d/anonmailserver.local <<'EOF'
[postfix]
enabled = true
[postfix-sasl]
enabled = true
[sieve]
enabled = true
[dovecot]
enabled = true
EOF

sed -i "s|^backend = auto$|backend = systemd|" /etc/fail2ban/jail.conf

# ---------------------------------------------------------------------------
# 11. SpamAssassin cron güncellemesi
# ---------------------------------------------------------------------------
if [ -f /etc/default/spamassassin ]; then
    sed -i "s|^CRON=0|CRON=1|" /etc/default/spamassassin
    printf "SpamAssassin yeniden başlatılıyor..."
    service spamassassin restart && printf " ...tamamlandı\n"
    systemctl enable spamassassin
elif [ -f /etc/default/spamd ]; then
    sed -i "s|^CRON=0|CRON=1|" /etc/default/spamd
    printf "Spamd yeniden başlatılıyor..."
    service spamd restart && printf " ...tamamlandı\n"
    systemctl enable spamd
else
    printf "!!! Ne /etc/default/spamassassin ne de /etc/default/spamd bulundu; incelenmesi gerekiyor.\n"
fi

# Servisleri yeniden başlat ve etkinleştir
for x in opendkim dovecot postfix fail2ban; do
    printf "%s yeniden başlatılıyor..." "$x"
    service "$x" restart && printf " ...tamamlandı\n"
    systemctl enable "$x"
done

# ---------------------------------------------------------------------------
# 12. DNS kayıtlarını üret
# ---------------------------------------------------------------------------
pval="$(tr -d '\n' <"/etc/postfix/dkim/$domain/$subdom.txt" | sed "s/k=rsa.* \"p=/k=rsa; p=/;s/\"\s*\"//;s/\"\s*).*//" | grep -o 'p=.*')"
dkimentry="$subdom._domainkey.$domain	TXT	v=DKIM1; k=rsa; $pval"
dmarcentry="_dmarc.$domain	TXT	v=DMARC1; p=reject; rua=mailto:postmaster@$domain; fo=1"
if [ -n "$ipv6" ]; then
    spfentry="$domain	TXT	v=spf1 mx a:$maildomain ip4:$ipv4 ip6:$ipv6 -all"
else
    spfentry="$domain	TXT	v=spf1 mx a:$maildomain ip4:$ipv4 -all"
fi
mxentry="$domain	MX	10	$maildomain	300"

# postmaster kullanıcısını oluştur
useradd -m -G mail postmaster 2>/dev/null

# Postmaster postalarını aylık temizleyen cron görevi
cat > /etc/cron.weekly/postmaster-clean <<'EOF'
#!/bin/sh
# 30 günden eski postmaster postalarını sil
find /home/postmaster/Mail -type f -mtime +30 -name '*.mail*' -delete >/dev/null 2>&1
exit 0
EOF
chmod 755 /etc/cron.weekly/postmaster-clean

# Certbot yenileme sonrası servisleri yeniden yükle
grep -q '^deploy-hook = echo "$RENEWED_DOMAINS" | grep -q' /etc/letsencrypt/cli.ini 2>/dev/null ||
    printf '\ndeploy-hook = echo "$RENEWED_DOMAINS" | grep -q '"'"'%s'"'"' && service postfix reload && service dovecot reload\n' "$maildomain" >> /etc/letsencrypt/cli.ini

# DNS kayıtlarını dosyaya kaydet
cat > "$HOME/dns_anonmailserver" <<EOF
NOTE: Elements in the entries might appear in a different order in your registrar's DNS settings.
$dkimentry
$dmarcentry
$spfentry
$mxentry
EOF

# ---------------------------------------------------------------------------
# 13. Sonuç ve DNS kayıtları
# ---------------------------------------------------------------------------
printf "\033[31m
 _   _
| \ | | _____      ___
|  \| |/ _ \ \ /\ / (_)
| |\  | (_) \ V  V / _
|_| \_|\___/ \_/\_/ (_)\033[0m

Aşağıdaki 4 kaydı DNS TXT/MX kayıtlarınıza (registrar veya DNS
sunucunuzda) ekleyin:
\033[32m
%s

%s

%s

%s
\033[0m
NOT: Registrar web arayüzünde girerken baştaki '.%s' kısmını atlamak
gerekebilir.

Bu kayıtlar \033[34m~/dns_anonmailserver\033[0m dosyasına da kaydedildi.

İşlem tamamlandı! Kullanıcı/hesap ekleme ve giriş yapma için README'ye
bakın.

Yapımcı: anonsec (https://anonsec.tr)
\n" "$dkimentry" "$dmarcentry" "$spfentry" "$mxentry" "$domain"
