-- 开台计时方式新增 3=全天（当日 00:00-24:00 全包，不计时，仅按预估消费金额收款）
-- SQLite 不支持修改列级 CHECK，需要重建 table_session：
-- 1. 先备份会话数据与 consumption_record.session_id 关联（DROP TABLE 会触发 ON DELETE SET NULL）
-- 2. 重建表结构（含 timing_mode IN (1, 2, 3)）并回填数据与索引
-- 3. 恢复消费流水的会话关联后删除备份表

CREATE TABLE table_session_backup AS
SELECT * FROM table_session;

CREATE TABLE consumption_session_backup AS
SELECT consumption_id, session_id
  FROM consumption_record
 WHERE session_id IS NOT NULL;

DROP TABLE table_session;

-- status: 1=使用中、2=已结束
-- timing_mode: 1=按购买时长倒计时、2=实际计时、3=全天
CREATE TABLE table_session (
  session_id INTEGER PRIMARY KEY,
  table_id INTEGER NOT NULL,
  customer_id INTEGER NOT NULL,
  category_id INTEGER NOT NULL,
  status INTEGER NOT NULL DEFAULT 1,
  planned_duration_minutes INTEGER NOT NULL,
  start_time TEXT NOT NULL,
  planned_end_time TEXT NOT NULL,
  timing_mode INTEGER NOT NULL DEFAULT 1
    CHECK (timing_mode IN (1, 2, 3)),
  total_amount_cents INTEGER NOT NULL DEFAULT 0,
  total_duration_minutes INTEGER NOT NULL DEFAULT 0,
  close_time TEXT,
  create_time TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  update_time TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (table_id) REFERENCES store_table (table_id) ON DELETE RESTRICT,
  FOREIGN KEY (customer_id) REFERENCES customer (customer_id) ON DELETE RESTRICT,
  FOREIGN KEY (category_id) REFERENCES craft_category (category_id) ON DELETE RESTRICT,
  CHECK (status IN (1, 2)),
  CHECK (planned_duration_minutes > 0),
  CHECK (total_duration_minutes >= 0),
  CHECK (total_amount_cents >= 0),
  CHECK (start_time GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]'),
  CHECK (planned_end_time GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]'),
  CHECK (close_time IS NULL OR close_time GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]'),
  CHECK (create_time GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]'),
  CHECK (update_time GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]')
) STRICT;

INSERT INTO table_session
  (session_id, table_id, customer_id, category_id, status, planned_duration_minutes,
   start_time, planned_end_time, timing_mode, total_amount_cents, total_duration_minutes,
   close_time, create_time, update_time)
SELECT
  session_id, table_id, customer_id, category_id, status, planned_duration_minutes,
  start_time, planned_end_time, timing_mode, total_amount_cents, total_duration_minutes,
  close_time, create_time, update_time
FROM table_session_backup;

-- 一个座位同时只允许一个进行中的会话
CREATE UNIQUE INDEX IF NOT EXISTS uk_table_session_active
  ON table_session (table_id) WHERE status = 1;

CREATE INDEX IF NOT EXISTS idx_table_session_customer
  ON table_session (customer_id);

CREATE INDEX IF NOT EXISTS idx_table_session_start
  ON table_session (start_time);

UPDATE consumption_record
   SET session_id = (
         SELECT backup.session_id
           FROM consumption_session_backup backup
          WHERE backup.consumption_id = consumption_record.consumption_id
       )
 WHERE consumption_id IN (SELECT consumption_id FROM consumption_session_backup);

DROP TABLE table_session_backup;
DROP TABLE consumption_session_backup;
