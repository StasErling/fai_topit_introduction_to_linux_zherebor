#!/bin/bash
usage() {
echo "Использование: $0 [-h] [файл_отчета]"
}
die() {
echo "Ошибка: $1" >&2
exit 1
}
check_privileges() {
if [ "$EUID" -eq 0 ]; then
priv=""
access="root"
else
if [ -z "$(which sudo)" ]; then
die "Нужны права root или sudo"
fi
if [ -z "$(id -nG | grep -w sudo)" ]; then
die "Пользователь не состоит в группе sudo"
fi
sudo -v
if [ "$?" -ne 0 ]; then
die "Нет доступа к sudo"
fi
priv="sudo"
access="sudo"
fi
}
check_tool() {
if [ -z "$(which "$1")" ]; then
if [ ! -x "/usr/sbin/$1" ]; then
die "Не найдена команда $1. Установите пакет $2"
fi
fi
}
write_section() {
echo "========$1========" >> "$REPORT"
cat "$2" >> "$REPORT"
}
log_run() {
echo "Скрипт v5 запущен: $(date). Отчет: $REPORT" >> PASSPORT/log/report.log
}
cleanup() {
if [ -n "${TMP_DIR:-}" ] && [ -d "$TMP_DIR" ]; then
    find "$TMP_DIR" -maxdepth 1 -type f -name "*.tmp" -delete
    rmdir "$TMP_DIR"
fi
}

storage_value() {
    local value
    value=$("$@" 2>/dev/null) || value=""
    printf '%s' "${value:-—}"
}

collect_storage() {
    local LC_ALL=C
    export LC_ALL

    local dev kind parent size sector sectors model
    local pttype partuuid fstype uuid label mountpoint
    local usage fs_size used percent
    local src target options
    local pv_rows vg_rows lv_rows

    printf 'Устройство | Размер | Сектор (байт) | Секторы по 512 байт | Модель\n' > "$TMP_DIR/disks.tmp"

    printf 'Раздел | Родительский диск | Размер | Таблица разделов | PARTUUID\n' > "$TMP_DIR/partitions.tmp"

    printf 'Устройство | Тип/сигнатура | UUID | Метка | Размер устройства | Размер ФС | Занято | Использовано\n' > "$TMP_DIR/filesystems.tmp"

    while read -r dev kind; do
        size=$(storage_value lsblk -dn -o SIZE "$dev")

        if [ "$kind" = "disk" ]; then
            sector=$(storage_value $priv env LC_ALL=C blockdev --getss "$dev")
            sectors=$(storage_value $priv env LC_ALL=C blockdev --getsz "$dev")
            model=$(storage_value lsblk -dn -o MODEL "$dev")

            printf '%s | %s | %s | %s | %s\n' \
                "$dev" "$size" "$sector" "$sectors" "$model" \
                >> "$TMP_DIR/disks.tmp"
        fi

        if [ "$kind" = "part" ]; then
            parent=$(lsblk -dn -o PKNAME "$dev")

            if [ -n "$parent" ]; then
                parent="/dev/$parent"
                pttype=$(storage_value lsblk -dn -o PTTYPE "$parent")
            else
                parent="—"
                pttype="—"
            fi

            partuuid=$(storage_value lsblk -dn -o PARTUUID "$dev")

            printf '%s | %s | %s | %s | %s\n' \
                "$dev" "$parent" "$size" "$pttype" "$partuuid" \
                >> "$TMP_DIR/partitions.tmp"
        fi

        fstype=$(lsblk -dn -o FSTYPE "$dev")

        if [ -n "$fstype" ] || [ "$kind" = "part" ] || [ "$kind" = "disk" ]; then
            uuid=$(storage_value $priv env LC_ALL=C blkid -s UUID -o value "$dev")
            label=$(storage_value $priv env LC_ALL=C blkid -s LABEL -o value "$dev")
            mountpoint=$(lsblk -dn -o MOUNTPOINT "$dev")

            fs_size=""
            used=""
            percent=""

            if [ -n "$mountpoint" ] && [ "$mountpoint" != "[SWAP]" ]; then
                usage=$(df -h --output=size,used,pcent -- "$mountpoint" 2>/dev/null |
                    awk 'NR > 1 && $3 ~ /^[0-9]+%$/ {print $1, $2, $3; exit}')

                read -r fs_size used percent <<< "$usage"
            fi

            printf '%s | %s | %s | %s | %s | %s | %s | %s\n' \
                "$dev" "${fstype:-—}" "$uuid" "$label" "$size" \
                "${fs_size:-—}" "${used:-—}" "${percent:-—}" \
                >> "$TMP_DIR/filesystems.tmp"
        fi

    done < <(lsblk -lpn -e7 -o NAME,TYPE | sort -u)

    echo "Для несмонтированных ФС статистика df недоступна." >> "$TMP_DIR/filesystems.tmp"

    printf 'Источник | Точка монтирования | Тип | Опции\n' > "$TMP_DIR/mountpoints.tmp"

    findmnt -rn -o SOURCE,TARGET,FSTYPE,OPTIONS |
        awk '$1 ~ /^\/dev\//' >> "$TMP_DIR/mountpoints.tmp"

    printf '\nПроверка записей /etc/fstab:\n' >> "$TMP_DIR/mountpoints.tmp"

    while read -r src target fstype options; do
        [ "$fstype" = "swap" ] && continue

        src=$(printf '%b' "$src")
        target=$(printf '%b' "$target")

        if findmnt -rn --source "$src" --mountpoint "$target" >/dev/null 2>&1; then
            echo "$src -> $target: смонтировано"
        else
            echo "$src -> $target: НЕ СМОНТИРОВАНО"
        fi

    done < <(findmnt --fstab --evaluate -rn -o SOURCE,TARGET,FSTYPE,OPTIONS) \
        >> "$TMP_DIR/mountpoints.tmp"

    if $priv env LC_ALL=C sh -c 'command -v pvs >/dev/null && command -v vgs >/dev/null && command -v lvs >/dev/null'; then

        pv_rows=$($priv env LC_ALL=C pvs --noheadings --separator ' | ' \
            -o pv_name,pv_uuid,vg_name,pv_size,pv_free 2>/dev/null)

        vg_rows=$($priv env LC_ALL=C vgs --noheadings --separator ' | ' \
            -o vg_name,pv_count,lv_count,vg_size,vg_free 2>/dev/null)

        lv_rows=$($priv env LC_ALL=C lvs -a --segments --noheadings --separator ' | ' \
            -o vg_name,lv_name,lv_size,segtype,devices 2>/dev/null)

        if [ -n "$pv_rows$vg_rows$lv_rows" ]; then
            {
                echo "Физические тома (PV):"
                echo "PV | UUID | VG | Размер | Свободно"
                printf '%s\n' "${pv_rows:-Нет данных}"

                echo
                echo "Группы томов (VG):"
                echo "VG | Количество PV | Количество LV | Размер | Свободно"
                printf '%s\n' "${vg_rows:-Нет данных}"

                echo
                echo "Логические тома (LV):"
                echo "VG | LV | Размер | Тип отображения | Устройства"
                printf '%s\n' "${lv_rows:-Нет данных}"
            } > "$TMP_DIR/lvm.tmp"
        else
            echo "LVM не используется" > "$TMP_DIR/lvm.tmp"
        fi
    else
        echo "LVM не используется" > "$TMP_DIR/lvm.tmp"
    fi
}

if [ "$1" = "-h" ]; then
usage
exit 0
fi
if [ "$#" -gt 1 ]; then
usage
exit 1
fi
REPORT="${1:-PASSPORT/inventory.txt}"
check_privileges
check_tool lscpu util-linux
check_tool dmidecode dmidecode
check_tool lspci pciutils
check_tool chage passwd
check_tool sshd openssh-server
check_tool ps procps
check_tool lsblk util-linux
check_tool blkid util-linux
check_tool blockdev util-linux
check_tool findmnt util-linux
check_tool df coreutils
mkdir -p PASSPORT/tmp PASSPORT/log || die "Не удалось создать каталоги"
TMP_DIR=$(mktemp -d PASSPORT/tmp/run.XXXXXX) || die "Не удалось создать временный каталог"
trap cleanup EXIT
trap 'exit 1' INT TERM
hostname > "$TMP_DIR/host.tmp"
date >> "$TMP_DIR/host.tmp"
whoami > "$TMP_DIR/users.tmp"
who >> "$TMP_DIR/users.tmp"
pwd > "$TMP_DIR/directory.tmp"
ls >> "$TMP_DIR/directory.tmp"
uname -s > "$TMP_DIR/kernel.tmp"
uname -r >> "$TMP_DIR/kernel.tmp"
uname -m >> "$TMP_DIR/kernel.tmp"
lscpu > "$TMP_DIR/cpu.tmp"
$priv /usr/sbin/dmidecode -t baseboard > "$TMP_DIR/board.tmp"
$priv /usr/sbin/dmidecode -t bios > "$TMP_DIR/bios.tmp"
lspci > "$TMP_DIR/pci.tmp"
cat /proc/meminfo > "$TMP_DIR/memory.tmp"
cat /proc/cpuinfo > "$TMP_DIR/cpuinfo.tmp"
cat /etc/os-release > "$TMP_DIR/os.tmp"
getent passwd | awk -F: '$3 == 0 || ($3 >= 1000 && $3 < 60000) {print $1}' > "$TMP_DIR/usernames.tmp"
echo "" > "$TMP_DIR/security_users.tmp"
for user in $(cat "$TMP_DIR/usernames.tmp"); do
echo "Пользователь: $user" >> "$TMP_DIR/security_users.tmp"
echo "UID: $(id -u "$user")" >> "$TMP_DIR/security_users.tmp"
echo "Группы: $(id -nG "$user")" >> "$TMP_DIR/security_users.tmp"
if [ -z "$(which lastlog2)" ]; then
echo "Последний вход: нет данных" >> "$TMP_DIR/security_users.tmp"
else
login=$($priv lastlog2 -u "$user" 2>/dev/null | tail -n +2)
if [ -z "$login" ]; then
echo "Последний вход: нет данных" >> "$TMP_DIR/security_users.tmp"
else
echo "Последний вход: $login" >> "$TMP_DIR/security_users.tmp"
fi
fi
change=$($priv env LC_ALL=C chage -l "$user" 2>/dev/null | grep "Last password change")
if [ -z "$change" ]; then
echo "Последняя смена пароля: нет данных" >> "$TMP_DIR/security_users.tmp"
else
echo "$change" >> "$TMP_DIR/security_users.tmp"
fi
done
$priv /usr/sbin/sshd -T | grep -E '^(permitrootlogin|port|logingracetime|maxauthtries|passwordauthentication|pubkeyauthentication) ' > "$TMP_DIR/ssh.tmp"
echo "Параметры из конфигурационных файлов:" >> "$TMP_DIR/ssh.tmp"
grep -iE '^[[:space:]]*(PermitRootLogin|Port|LoginGraceTime|MaxAuthTries|PasswordAuthentication|PubkeyAuthentication)[[:space:]]' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf >> "$TMP_DIR/ssh.tmp" 2>/dev/null
echo "Источник параметров:" >> "$TMP_DIR/ssh.tmp"
for parameter in permitrootlogin port logingracetime maxauthtries passwordauthentication pubkeyauthentication; do
found=$(grep -ihE "^[[:space:]]*$parameter[[:space:]]" /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null)
if [ -z "$found" ]; then
echo "$parameter: явно не задан" >> "$TMP_DIR/ssh.tmp"
else
echo "$parameter: указан в конфигурации" >> "$TMP_DIR/ssh.tmp"
fi
done
ps -eo pid,ppid,user,%mem,cmd --sort=-%mem | head -n 6 > "$TMP_DIR/processes.tmp"
echo "Пользователи с пустыми паролями:" > "$TMP_DIR/suspicious.tmp"
empty=$($priv cat /etc/shadow | awk -F: '$2 == "" {print $1}')
if [ -z "$empty" ]; then
echo "Не обнаружены" >> "$TMP_DIR/suspicious.tmp"
else
echo "$empty" >> "$TMP_DIR/suspicious.tmp"
fi
echo "Пользователи с UID 0, кроме root:" >> "$TMP_DIR/suspicious.tmp"
zero=$(getent passwd | awk -F: '$3 == 0 && $1 != "root" {print $1}')
if [ -z "$zero" ]; then
echo "Не обнаружены" >> "$TMP_DIR/suspicious.tmp"
else
echo "$zero" >> "$TMP_DIR/suspicious.tmp"
fi
find /usr/bin /usr/sbin -type f -perm -4000 > "$TMP_DIR/suid.tmp"
collect_storage
collect_docker() {
    if ! command -v docker >/dev/null; then
        echo "Docker не установлен"
    elif ! systemctl is-active --quiet docker; then
        echo "Docker установлен, служба не запущена"
    else
        $priv docker version --format 'Клиент {{.Client.Version}}, сервер {{.Server.Version}}'
        printf 'Репозиторий\tТег\tID\tРазмер\n'
        $priv docker images --format '{{.Repository}}\t{{.Tag}}\t{{.ID}}\t{{.Size}}'
        local rows
        if ! rows=$($priv docker ps --format '{{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'); then
            echo "Ошибка получения списка контейнеров"
        elif [[ -z "$rows" ]]; then
            echo "Запущенных контейнеров нет"
        else
            printf 'ID\tИмя\tОбраз\tСтатус\tПорты\n%s\n' "$rows"
        fi
    fi
}
collect_docker > "$TMP_DIR/docker.tmp" 2>&1

echo "Версия отчета: v5" > "$REPORT"
if [ "$?" -ne 0 ]; then
die "Не удалось создать файл отчета"
fi
echo "Скрипт запущен пользователем: $(whoami)" >> "$REPORT"
echo "Права запуска: $access" >> "$REPORT"
write_section "Информация о хосте" "$TMP_DIR/host.tmp"
write_section "Информация о пользователях" "$TMP_DIR/users.tmp"
write_section "Информация о директории" "$TMP_DIR/directory.tmp"
write_section "Информация о ядре" "$TMP_DIR/kernel.tmp"
write_section "Информация об операционной системе" "$TMP_DIR/os.tmp"
write_section "Информация о процессоре" "$TMP_DIR/cpu.tmp"
echo "========Частота процессора========" >> "$REPORT"
grep "cpu MHz" "$TMP_DIR/cpuinfo.tmp" >> "$REPORT"
write_section "Информация об оперативной памяти" "$TMP_DIR/memory.tmp"
write_section "Информация о материнской плате" "$TMP_DIR/board.tmp"
write_section "Информация о BIOS" "$TMP_DIR/bios.tmp"
write_section "Информация о PCI устройствах" "$TMP_DIR/pci.tmp"
write_section "Пользователи и безопасность" "$TMP_DIR/security_users.tmp"
write_section "Параметры sshd" "$TMP_DIR/ssh.tmp"
write_section "Топ-5 процессов по памяти" "$TMP_DIR/processes.tmp"
write_section "Подозрительные учетные записи" "$TMP_DIR/suspicious.tmp"
write_section "Файлы с suid" "$TMP_DIR/suid.tmp"
write_section "Диски" "$TMP_DIR/disks.tmp"
write_section "Разделы" "$TMP_DIR/partitions.tmp"
write_section "Файловые системы" "$TMP_DIR/filesystems.tmp"
write_section "Точки монтирования" "$TMP_DIR/mountpoints.tmp"
write_section "LVM" "$TMP_DIR/lvm.tmp"
write_section "Docker" "$TMP_DIR/docker.tmp"
log_run
echo "Отчет создан: $REPORT"
