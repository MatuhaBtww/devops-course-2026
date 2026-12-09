# Конфигурация виртуальной машины devops-vm

Инструкция восстановления по практической работе №5. Параметры машины и исходный проброс проверены через VirtualBox. Адрес гостевого Host-only и состояние гостевых служб нужно подтвердить после входа в Ubuntu.

## 1. Параметры машины

VirtualBox, Ubuntu Server 24.04 LTS (64-bit), 2048 МБ памяти, два vCPU, динамический диск 25 ГБ по заданию. При установке задать имя `devops-vm`, создать `student`, выбрать весь диск и установить OpenSSH Server. Выполнить `sudo apt update && sudo apt upgrade -y`. При восстановлении со снимка `01-clean-install` повторная установка не требуется.

## 2. Сетевые интерфейсы

- Адаптер 1: NAT, DHCP, доступ к репозиториям пакетов. Типичный адрес `10.0.2.15`.
- Адаптер 2: Host-only, DHCP, прямой доступ с Windows в сети `192.168.56.0/24`. Адрес Windows `192.168.56.1`. Фактический адрес Ubuntu определить через `ip -brief address` и сопоставить с `devops.local` в Windows `C:\Windows\System32\drivers\etc\hosts`. Проверить `ping devops.local` и ключевой вход по имени.

На Ubuntu задать короткое имя `sudo hostnamectl set-hostname devops-vm`, в `/etc/hosts` указать `127.0.1.1 devops-vm.devops.local devops-vm` и проверить `hostname -f`.

## 3. Правило проброса портов

NAT-правило `ssh`: TCP `127.0.0.1:2222` Windows → гостевой порт `22` до hardening, затем `2222`. Адрес гостя в правиле оставить пустым. У запущенной машины изменить NAT-правило через `VBoxManage controlvm devops-vm natpf1` в два шага: `delete ssh`, затем `ssh,tcp,127.0.0.1,2222,,2222`. Сохранять предыдущий SSH-сеанс и консоль до проверки нового подключения.

## 4. Учётные записи

`student` используется на этапе первичной настройки и через консоль. Создать `devops` командой `sudo adduser devops`, добавить через `sudo usermod -aG sudo devops`. На Windows использовать отдельную пару `ssh-keygen -t ed25519 -C devops-vm-key -f ~/.ssh/devops_vm`. Сверить отпечаток хоста с консольной командой `sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` и установить только открытый ключ в `~devops/.ssh/authorized_keys` с владельцем `devops`, правами `700` на каталог и `600` на файл.

```sshconfig
Host devops
    HostName 127.0.0.1
    Port 2222
    User devops
    IdentityFile ~/.ssh/devops_vm
    IdentitiesOnly yes
```

Проверить `ssh devops` и `stat -c '%a %n' ~/.ssh ~/.ssh/authorized_keys`. Не включать приватные ключи и пароли в Git.

## 5. Служба SSH

Сохранить `/etc/ssh/sshd_config` как `/etc/ssh/sshd_config.backup`. Создать `/etc/ssh/sshd_config.d/99-hardening.conf`:

```text
Port 2222
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
PermitEmptyPasswords no
MaxAuthTries 3
LoginGraceTime 30
AllowUsers devops
X11Forwarding no
ClientAliveInterval 300
ClientAliveCountMax 2
```

Проверить, нет ли более ранней активной директивы `PasswordAuthentication` в `sshd_config.d`. Если она конфликтует, отключить её и убедиться через `sudo sshd -t` и `sudo sshd -T`, что действует нужное значение. Отключить `ssh.socket` через `sudo systemctl disable --now ssh.socket`, включить `sudo systemctl enable --now ssh.service`, затем `sudo systemctl restart ssh`. Проверить слушающий порт через `sudo ss -tlnp`, обновить проброс и открыть вторую сессию `ssh devops`. Отдельно проверить отказ для `root` и отказ при `-o PubkeyAuthentication=no`.

## 6. Правила межсетевого экрана

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow 2222/tcp comment 'SSH'
sudo ufw allow 80/tcp comment 'HTTP'
sudo ufw allow 443/tcp comment 'HTTPS'
sudo ufw enable
sudo ufw status numbered
```

После проверки новой SSH-сессии добавить `sudo ufw limit 2222/tcp comment 'SSH rate-limited'` и убедиться, что остаётся `LIMIT`, без более раннего `ALLOW` для `2222`. Включить `sudo ufw logging medium`. Проверить с Windows закрытый `8080/tcp` и разобрать `SRC`, `DST`, `PROTO`, `DPT` в `/var/log/ufw.log` или `sudo journalctl -k`.

## 7. Снимки состояния

Контрольные точки по методичке:

- `01-clean-install` после установки и обновления Ubuntu, до создания `devops`.
- `02-keys-configured` после входа `ssh devops` по ключу.
- `03-ssh-hardened` после применения `sshd` и проверок свежих подключений.

Проверить дерево командой `VBoxManage snapshot devops-vm list`. На госте выполнить `bash ~/audit.sh` после доставки `scripts/audit.sh`. На штатной конфигурации ожидается код `0`, при временном `MaxAuthTries 10` код `1`. Вернуть `MaxAuthTries 3` и повторно проверить аудит.

## 8. Веб-сервер

На госте установить `sudo apt install -y nginx rsync` после `sudo apt update`. Создать каталог `sudo install -d -o devops -g devops -m 755 /var/www/devops-site`. Файлы ресурса принадлежат `devops` и имеют права `644`: `www-data` читает их и проходит по каталогам, а доставку выполняет `devops`.

Сформировать сертификат сроком на 365 дней с именем `devops.local` в SAN:

```bash
sudo openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout /etc/ssl/private/devops.key -out /etc/ssl/certs/devops.crt \
  -subj '/CN=devops.local' -addext 'subjectAltName=DNS:devops.local'
sudo chmod 600 /etc/ssl/private/devops.key
sudo chmod 644 /etc/ssl/certs/devops.crt
```

Владелец ключа и сертификата `root`. На хост скопировать сертификат командой `scp devops:/etc/ssl/certs/devops.crt ~/devops.crt`. Закрытый ключ остаётся на сервере.

Создать `/etc/nginx/sites-available/devops-site`:

```nginx
server {
    listen 80;
    listen [::]:80;
    server_name devops.local;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl;
    listen [::]:443 ssl;
    server_name devops.local;
    ssl_certificate /etc/ssl/certs/devops.crt;
    ssl_certificate_key /etc/ssl/private/devops.key;
    ssl_protocols TLSv1.2 TLSv1.3;
    root /var/www/devops-site;
    index index.html;
    location / {
        try_files $uri $uri/ =404;
    }
    error_page 404 /404.html;
    access_log /var/log/nginx/devops-site.access.log;
    error_log /var/log/nginx/devops-site.error.log;
}
```

Активировать `sudo ln -s /etc/nginx/sites-available/devops-site /etc/nginx/sites-enabled/devops-site`, отключить ссылку `sudo unlink /etc/nginx/sites-enabled/default`, затем `sudo nginx -t && sudo systemctl reload nginx`. Проверить `curl -I http://devops.local` и `curl --cacert ~/devops.crt -I https://devops.local/`.

На Windows использовать существующий Linux-клиент WSL с `rsync`, `curl`, `git`, рабочим `ssh devops`, сертификатом в его домашнем каталоге и разрешением `devops.local`. Из рабочей копии выполнить `bash scripts/deploy.sh --dry-run`, затем `bash scripts/deploy.sh`. Проверить HTTP `404` и собственное тело страницы по адресу `https://devops.local/no-such-page`. Создать снимок `04-nginx-https` после проверки HTTPS. Для отрицательных проверок аудита использовать `AUDIT_CERT_MIN_DAYS=366 bash ~/audit.sh` и, отдельно, временно установить `666` для `index.html`, затем вернуть `644`.

## 9. Контейнеризация

Установить `docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin` и `docker-compose-plugin` из [официального APT-репозитория Docker для Ubuntu](https://docs.docker.com/engine/install/ubuntu/). Версии на данном узле проверить `docker version` и `docker compose version`. Добавить `devops` в группу `docker` через `sudo usermod -aG docker devops`. Проверить состав `getent group docker` и доступ в новой SSH-сессии через `docker run --rm hello-world`. Доступ к сокету Docker выдавать только доверенному администратору.

На хосте из корня репозитория выполнить:

```bash
rsync -avz --delete --exclude=.env --dry-run app/ devops:app/
rsync -avz --delete --exclude=.env app/ devops:app/
```

На госте проект находится в `/home/devops/app`. При первом развёртывании создать `.env` на сервере с правами `600` и случайным паролем:

```bash
cd ~/app
if [ ! -e .env ]; then
    (umask 077; sed "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$(openssl rand -hex 16)/" .env.example > .env)
fi
docker compose up -d --build
docker compose ps
```

Оставить `.env` на госте. Сервисы `app` и `db` используют сеть `app_backend`. Встроенный DNS разрешает имя `db`. Каталог данных PostgreSQL `/var/lib/postgresql/data` расположен в именованном томе `app_db_data`. Команда `docker compose down` сохраняет данные. В учебном опыте `docker compose down -v` сбрасывает счётчик удалением тома.

Порт `127.0.0.1:5000/tcp` опубликован для Nginx внутри VM, порт `5432/tcp` не опубликован. В HTTPS-блоке `/etc/nginx/sites-available/devops-site` добавить:

```nginx
location /app/ {
    proxy_pass http://127.0.0.1:5000/;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```

Проверить `sudo nginx -t && sudo systemctl reload nginx`, обращение по `https://devops.local/app/health` через `curl --cacert ~/devops.crt`, доступность статического `/`, `docker compose exec app id` и `bash ~/audit.sh`. После проверки сохранить снимок `05-docker-compose`.

## 10. Ansible

Проект `ansible/` запускается из Linux/WSL на управляющем узле. Цель: отдельный чистый стенд Ubuntu Server 24.04 amd64 для ПР №11, с разрешённым SSH на порту 22. Не применять поверх работающих ПР №7–8: их приложение уже занимает 127.0.0.1:5000, а SSH перенесён на 2222.

`inventory/bootstrap.ini` использует `student` и пароль через интерактивный запрос. `inventory/prod.ini` использует `devops` и отдельный ключ `~/.ssh/devops_vm`. Сверить ключ хоста до первого подключения. Роли `base`, `ssh`, `nginx` и `app` обслуживают пакеты, доступ и UFW, reverse proxy и контейнер соответственно.

Образ: `ghcr.io/matuhabtww/devops-ci-app`. Перед запуском задать в `DEVOPS_VM_HOST` фактический IP Host-only, в `DEVOPS_APP_TAG` полный SHA подтверждённого зелёного образа. Порт приложения `127.0.0.1:5000`. Контрольные URL: `http://127.0.0.1:5000/health` на VM и `http://$DEVOPS_VM_HOST/health` с управляющего узла через Nginx.

```bash
cd ansible
ansible-galaxy collection install -r requirements.yml
ansible-playbook --syntax-check site.yml
ansible-playbook -i inventory/bootstrap.ini site.yml --ask-pass --ask-become-pass
ansible-playbook site.yml
ansible-playbook verify.yml
```

Фактические адрес, SHA развёрнутого образа и `PLAY RECAP` фиксируются после запуска на стенде.
