# anonmailserver

[English](#english) | [Türkçe](#türkçe)

---

## English

### What is this?

`anonmailserver` is a single-shell-script mail server installer for Debian/Ubuntu.
It sets up a complete, modern email server with one command, following the
philosophy of keeping things simple: no SQL database, no webmail — just
standard Unix users and proven mail software.

Author / Maintainer: **anonsec** — https://anonsec.tr

### What it installs

- **Postfix** — send & receive mail (SMTP).
- **Dovecot** — deliver mail to clients (IMAP/POP3).
- **SpamAssassin** — spam filtering + custom rules.
- **OpenDKIM** — email authentication (so Gmail/Outlook accept your mail).
- **Certbot** — Let's Encrypt SSL certificates (or a self-signed cert).
- **fail2ban** — brute-force protection for the above.
- Native PAM login integration between Postfix and Dovecot.

### What it does NOT do

- No SQL database; normal Unix system users are used for accounts/passwords.
- No graphical webmail (Roundcube/SquirrelMail). Use Thunderbird, K-9, mutt, etc.
- No multi-tenant hosting panel.

### Prerequisites

1. A Debian or Ubuntu server with a static public IP.
2. DNS records pointing your domain (and `mail.` subdomain) to the server's
   IPv4 (and IPv6 if available).
3. Mail ports unblocked by your VPS provider (open a ticket asking them).

### Quick install (easy)

```sh
# Download
curl -LO https://git.anonsec.tr/anonsec/anonmailserver/raw/branch/main/anonmailserver.sh
# (or from GitHub)
# curl -LO https://raw.githubusercontent.com/4n0nym0us-tr/anonmailserver/main/anonmailserver.sh

# Make executable and run as root
chmod +x anonmailserver.sh
sudo ./anonmailserver.sh
```

When the Postfix installer dialog appears, select **"Internet Site"** and enter
your full domain **without** a subdomain, e.g. `example.com`.

Help: `sudo sh anonmailserver.sh --help`

### Configuration (optional)

Edit the top of `anonmailserver.sh` before running:

| Variable | Default | Description |
|---|---|---|
| `selfsigned` | `no` | `yes` = self-signed cert, no DKIM/Certbot (isolated/VPN use) |
| `allow_suboptimal_ciphers` | `yes` | Allow weaker TLS ciphers |
| `mailbox_format` | `maildir` | `maildir` or `sdbox` |
| `allowed_protocols` | ` imap pop3 ` | Enable imap/pop3 |
| `use_cert_config` | `no` | Auto-generate self-signed cert details |
| `country_name` / `state_or_province_name` / `organization_name` | empty | Cert subject fields |
| `MAIL_SUBDOM` (env) | `mail` | Mail subdomain |

### Mandatory finishing touches

1. **Unblock mail ports** at your VPS provider.
2. **Add DNS records** printed at the end (and saved to `~/dns_anonmailserver`):
   - MX record → `mail.yourdomain.tld`
   - SPF TXT record
   - DMARC TXT record
   - DKIM TXT record (uniquely generated per install)
3. **Set rDNS/PTR** record to `mail.yourdomain.tld` (IPv4 + IPv6).

### Adding more domains

```sh
sudo sh adddomain.sh newdomain.com
```

DNS records for the new domain are printed and appended to
`~/dns_anonmailserver_added`.

### Creating mail users/accounts

Any Unix user in the `mail` group can receive mail:

```sh
useradd -m -G mail billy
passwd billy
# existing user:
usermod -a -G mail cassie
```

Mail appears in `~/Mail/`. For terminal access install `mutt` and set
`set spoolfile="+Inbox"` in `~/.muttrc`.

### Logging in from mail clients

- SMTP server: `mail.yourdomain.tld`, port **465**
- IMAP server: `mail.yourdomain.tld`, port **993**

### Isolated / self-signed mode

Set `selfsigned="yes"` in the script. This skips OpenDKIM/Certbot and creates
a 100-year self-signed certificate. Useful for local-network notification
collectors or private VPN messaging. Such a server cannot deliver to public
providers directly.

### Troubleshooting

- Check `journalctl -xe` first.
- Verify DNS: https://intodns.com/
- Test DKIM: https://appmaildev.com/en/dkim
- Blacklist check: https://mxtoolbox.com/blacklists.aspx
- Super tool: https://mxtoolbox.com/SuperTool.aspx

### License

GPL-3.0. See `LICENSE`.

---

## Türkçe

### Bu nedir?

`anonmailserver`, Debian/Ubuntu için tek kabuk betiğiyle çalışan bir e-posta
sunucusu kurulum aracıdır. Tek komutla eksiksiz ve modern bir mail sunucusu
kurar. Felsefesi sadeliktir: SQL veritabanı yok, webmail yok — sadece
standart Unix kullanıcıları ve kanıtlanmış mail yazılımları.

Yapımcı / Bakımcı: **anonsec** — https://anonsec.tr

### Neler kurar

- **Postfix** — mail gönderme ve alma (SMTP).
- **Dovecot** — istemcilere mail teslimi (IMAP/POP3).
- **SpamAssassin** — spam filtresi + özel kurallar.
- **OpenDKIM** — e-posta doğrulama (Gmail/Outlook'un mailinizi kabul etmesi için).
- **Certbot** — Let's Encrypt SSL sertifikaları (veya kendinden imzalı sertifika).
- **fail2ban** — yukarıdakiler için kaba kuvvet koruması.
- Postfix ile Dovecot arasında yerel PAM giriş entegrasyonu.

### Neler yapmaz

- SQL veritabanı kullanmaz; hesap/şifre için normal Unix sistem kullanıcıları kullanılır.
- Grafiksel webmail (Roundcube/SquirrelMail) kurmaz. Thunderbird, K-9, mutt vb. kullanın.
- Çok kiracılı hosting paneli değildir.

### Gereksinimler

1. Statik genel IP'li bir Debian veya Ubuntu sunucu.
2. Alan adınızın (ve `mail.` alt alan adının) sunucunun IPv4 (ve varsa IPv6)
   adresine işaret eden DNS kayıtları.
3. VPS sağlayıcınızın mail portlarını engellememiş olması (engel varsa ticket açın).

### Hızlı kurulum (kolay)

```sh
# İndir
curl -LO https://git.anonsec.tr/anonsec/anonmailserver/raw/branch/main/anonmailserver.sh
# (veya GitHub'dan)
# curl -LO https://raw.githubusercontent.com/4n0nym0us-tr/anonmailserver/main/anonmailserver.sh

# Çalıştırılabilir yap ve root olarak çalıştır
chmod +x anonmailserver.sh
sudo ./anonmailserver.sh
```

Postfix kurulum penceresi çıktığında **"Internet Site"** seçin ve tam alan
adınızı (alt alan adı olmadan) girin, örn. `example.com`.

Yardım: `sudo sh anonmailserver.sh --help`

### Yapılandırma (isteğe bağlı)

Çalıştırmadan önce `anonmailserver.sh` dosyasının üst kısmını düzenleyin:

| Değişken | Varsayılan | Açıklama |
|---|---|---|
| `selfsigned` | `no` | `yes` = kendinden imzalı sertifika, DKIM/Certbot yok (izole/VPN) |
| `allow_suboptimal_ciphers` | `yes` | Zayıf TLS şifrelerine izin ver |
| `mailbox_format` | `maildir` | `maildir` veya `sdbox` |
| `allowed_protocols` | ` imap pop3 ` | imap/pop3 etkinleştir |
| `use_cert_config` | `no` | Kendinden imzalı sertifika bilgilerini otomatik üret |
| `country_name` / `state_or_province_name` / `organization_name` | boş | Sertifika konu alanları |
| `MAIL_SUBDOM` (ortam) | `mail` | Mail alt alan adı |

### Zorunlu son rötuşlar

1. VPS sağlayıcınızda **mail portlarını açın**.
2. Betik sonunda yazdırılan (ve `~/dns_anonmailserver` dosyasına kaydedilen)
   **DNS kayıtlarını** ekleyin:
   - MX kaydı → `mail.alanadiniz.tld`
   - SPF TXT kaydı
   - DMARC TXT kaydı
   - DKIM TXT kaydı (her kurulumda benzersiz üretilir)
3. `mail.alanadiniz.tld` için **rDNS/PTR** kaydı ayarlayın (IPv4 + IPv6).

### Yeni alan adı ekleme

```sh
sudo sh adddomain.sh yenialan.com
```

Yeni alan adının DNS kayıtları yazdırılır ve `~/dns_anonmailserver_added`
dosyasına eklenir.

### Mail kullanıcıları/hesapları oluşturma

`mail` grubundaki her Unix kullanıcısı mail alabilir:

```sh
useradd -m -G mail billy
passwd billy
# mevcut kullanıcı için:
usermod -a -G mail cassie
```

Mailler `~/Mail/` altında görünür. Terminalden erişmek için `mutt` kurun ve
`~/.muttrc` dosyasına `set spoolfile="+Inbox"` ekleyin.

### Mail istemcilerinden giriş

- SMTP sunucusu: `mail.alanadiniz.tld`, port **465**
- IMAP sunucusu: `mail.alanadiniz.tld`, port **993**

### İzole / kendinden imzalı mod

Betiğin içinde `selfsigned="yes"` yapın. OpenDKIM/Certbot atlanır ve 100 yıl
geçerli kendinden imzalı sertifika üretilir. Yerel ağ bildirim toplayıcıları
veya VPN üzerinden özel mesajlaşma için uygundur. Böyle bir sunucu public
sağlayıcılara doğrudan mail gönderemez.

### Sorun giderme

- Önce `journalctl -xe` kontrol edin.
- DNS doğrulama: https://intodns.com/
- DKIM testi: https://appmaildev.com/en/dkim
- Kara liste kontrolü: https://mxtoolbox.com/blacklists.aspx
- Süper araç: https://mxtoolbox.com/SuperTool.aspx

### Lisans

GPL-3.0. `LICENSE` dosyasına bakın.

---

Made with ❤️ by **anonsec** — https://anonsec.tr