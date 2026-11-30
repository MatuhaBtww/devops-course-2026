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
