#!/usr/bin/env bash
#
# https://product-docs-repo.illumio.com/Tech-Docs/Core/25.4/Admin/out/en/pce-administration/about-the-pce-databases/pce-database-backup.html#UUID-4565be84-5314-f3ad-1199-6492b1da829c_id_using
#
# Policy Database backup paths
POLICY_DB_BACKUP_DIR='/xxx'
POLICY_DB_ARCHIVE_DIR='/xxx/policy_db_archive'
ARCHIVE_DAYS_TO_KEEP=7

# Traffic DB backup method (anything but PGBACKREST reverts to dump method)
TRAFFIC_BACKUP_METHOD='PGBACKREST' 

# Traffic backup paths for non PGBACKREST
TRAFFIC_DB_BACKUP_DIR='/yyy'
TRAFFIC_DB_ARCHIVE_DIR='/yyy/traffic_db_archive'

LOG_DIR='/zzz'

NODE=$(hostname -s)
TODAY=$(date +"%Y%m%d%H%M%S")
LOGFILE="${LOG_DIR}/${0##*/}_${NODE}_${TODAY}.log"

# Housekeeping - archive old files
mv $POLICY_DB_BACKUP_DIR/*.dump $POLICY_DB_ARCHIVE_DIR
mv $POLICY_DB_BACKUP_DIR/*.log $LOG_DIR
mv $TRAFFIC_DB_BACKUP_DIR/*.dump $TRAFFIC_DB_ARCHIVE_DIR
mv $TRAFFIC_DB_BACKUP_DIR/*.log $LOG_DIR

# Remove old archive backups (ARCHIVE_DAYS_TO_KEEP retention)
find $POLICY_DB_ARCHIVE_DIR  -type f -mtime +${ARCHIVE_DAYS_TO_KEEP} -execdir rm -- '{}' \;
find $TRAFFIC_DB_ARCHIVE_DIR -type f -mtime +${ARCHIVE_DAYS_TO_KEEP} -execdir rm -- '{}' \;

# Compress old log files
find $LOG_DIR -type f -name "*.log" -mtime +7 -execdir gzip -9 {} \; 

# Use fifo pipe to redirect stdout/stderr
PIPE="/tmp/myPIPE.$$"
mkfifo "$PIPE"
tee -a "${LOGFILE}" < "$PIPE" &

# Redirect all script output to a logfile as well as their normal locations
exec >"$PIPE" 2>&1

# Number of days backups to keep
DAYSTOKEEP=3

# Get current epoch time
CURRENT=$(date +\%s)

echo "Backup start time: $(date)"
echo " "

# Determine if redis master or slave
MODIFIED=$(stat -c "%Y" /var/lib/illumio-pce/data/redis/redis_traffic_0_master.rdb)
if [ $? == "1" ]; then
    MODIFIED=0
fi

if [ $((${CURRENT} - ${MODIFIED})) -gt 1800 ]; then
   REDIS="redis-slave"
else REDIS="redis-master"
fi

# Backup dump files
CONFIG_FILENAME="policy_backup_$(date +\%Y\%m\%d%H%M%S)-${REDIS}.dump"
TRAFFIC_FILENAME="traffic_backup_$(date +\%Y\%m\%d%H%M%S).dump"

# Execute policy db backup
echo "Policy DB backup begins: $(date)"
su -s /bin/sh - ilo-pce -c "illumio-pce-db-management dump --no-include-events --file ${POLICY_DB_BACKUP_DIR}/${CONFIG_FILENAME} "
echo "Policy DB backup ends: $(date) "
echo " "

# Execute traffic db backup
echo "Traffic DB backup begins: $(date)"

if [[ $TRAFFIC_BACKUP_METHOD == 'PGBACKREST' ]] ; then
   su -s /bin/sh - ilo-pce -c "illumio-pce-db-management traffic cluster-backup" #pgBackRest 
else su -s /bin/sh - ilo-pce -c "illumio-pce-db-management traffic dump --file ${TRAFFIC_DB_BACKUP_DIR}/${TRAFFIC_FILENAME} " #Dump file
fi

echo "Traffic DB backup ends: $(date) "
echo " "
echo "Logs saved to: ${LOGFILE}"

echo " "
echo "Backup end time: $(date)"
