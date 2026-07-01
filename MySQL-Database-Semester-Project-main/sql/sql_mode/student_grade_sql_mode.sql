CREATE DATABASE IF NOT EXISTS student_grade_sql_mode
  DEFAULT CHARACTER SET utf8mb4
  DEFAULT COLLATE utf8mb4_0900_ai_ci;
USE student_grade_sql_mode;

SET FOREIGN_KEY_CHECKS = 0;

DROP TRIGGER IF EXISTS trg_grade_ai_recalc_credits;
DROP TRIGGER IF EXISTS trg_grade_au_recalc_credits;
DROP TRIGGER IF EXISTS trg_grade_ad_recalc_credits;

DROP PROCEDURE IF EXISTS sp_recalc_student_credits;
DROP PROCEDURE IF EXISTS sp_create_department;
DROP PROCEDURE IF EXISTS sp_update_department;
DROP PROCEDURE IF EXISTS sp_delete_department;
DROP PROCEDURE IF EXISTS sp_create_major;
DROP PROCEDURE IF EXISTS sp_update_major;
DROP PROCEDURE IF EXISTS sp_delete_major;
DROP PROCEDURE IF EXISTS sp_create_course;
DROP PROCEDURE IF EXISTS sp_update_course;
DROP PROCEDURE IF EXISTS sp_delete_course;
DROP PROCEDURE IF EXISTS sp_create_teacher;
DROP PROCEDURE IF EXISTS sp_update_teacher;
DROP PROCEDURE IF EXISTS sp_delete_teacher;
DROP PROCEDURE IF EXISTS sp_assign_teacher_course;
DROP PROCEDURE IF EXISTS sp_remove_teacher_course;
DROP PROCEDURE IF EXISTS sp_create_student;
DROP PROCEDURE IF EXISTS sp_update_student;
DROP PROCEDURE IF EXISTS sp_delete_student;
DROP PROCEDURE IF EXISTS sp_upsert_grade;
DROP PROCEDURE IF EXISTS sp_delete_grade;

DROP VIEW IF EXISTS v_course_list;
DROP VIEW IF EXISTS v_student_detail;
DROP VIEW IF EXISTS v_teacher_course;
DROP VIEW IF EXISTS v_grade_detail;
DROP VIEW IF EXISTS v_grade_statistics_overall;
DROP VIEW IF EXISTS v_grade_statistics_by_course;

DROP TABLE IF EXISTS grade;
DROP TABLE IF EXISTS teacher_course;
DROP TABLE IF EXISTS student;
DROP TABLE IF EXISTS course;
DROP TABLE IF EXISTS teacher;
DROP TABLE IF EXISTS major;
DROP TABLE IF EXISTS department;

SET FOREIGN_KEY_CHECKS = 1;

CREATE TABLE department (
    dept_id          INT NOT NULL AUTO_INCREMENT,
    dept_code        VARCHAR(20)  NOT NULL COMMENT '院系代码',
    dept_name        VARCHAR(100) NOT NULL COMMENT '院系名称',
    office_location  VARCHAR(255) NULL COMMENT '办公地点',
    phone            VARCHAR(20)  NULL COMMENT '电话',
    created_at       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (dept_id),
    UNIQUE KEY uk_department_code (dept_code),
    UNIQUE KEY uk_department_name (dept_name)
) ENGINE=InnoDB COMMENT='院系';

CREATE TABLE major (
    major_id                  INT NOT NULL AUTO_INCREMENT,
    major_name                VARCHAR(100) NOT NULL COMMENT '专业名称',
    dept_id                   INT NOT NULL COMMENT '所属院系',
    required_credits_bachelor INT NOT NULL DEFAULT 0 COMMENT '本科学位要求学分',
    required_credits_master   INT NOT NULL DEFAULT 0 COMMENT '硕士学位要求学分',
    created_at                TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at                TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (major_id),
    UNIQUE KEY uk_major_name_dept (major_name, dept_id),
    KEY idx_major_dept (dept_id),
    CONSTRAINT fk_major_dept FOREIGN KEY (dept_id)
        REFERENCES department(dept_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_major_bachelor_credits CHECK (required_credits_bachelor >= 0),
    CONSTRAINT chk_major_master_credits CHECK (required_credits_master >= 0)
) ENGINE=InnoDB COMMENT='专业';

CREATE TABLE course (
    course_id     VARCHAR(20)  NOT NULL COMMENT '课程编号',
    course_name   VARCHAR(100) NOT NULL COMMENT '课程名',
    description   TEXT NULL COMMENT '课程说明',
    hours         INT NOT NULL DEFAULT 0 COMMENT '学时',
    credits       INT NOT NULL DEFAULT 0 COMMENT '学分',
    degree_level  VARCHAR(20) NOT NULL COMMENT '学位等级',
    dept_id       INT NOT NULL COMMENT '开课院系',
    created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (course_id),
    KEY idx_course_dept (dept_id),
    CONSTRAINT fk_course_dept FOREIGN KEY (dept_id)
        REFERENCES department(dept_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_course_hours CHECK (hours >= 0),
    CONSTRAINT chk_course_credits CHECK (credits >= 0),
    CONSTRAINT chk_course_degree CHECK (degree_level IN ('本科','硕士','博士'))
) ENGINE=InnoDB COMMENT='课程';

CREATE TABLE teacher (
    teacher_id VARCHAR(20) NOT NULL COMMENT '教师编号',
    name       VARCHAR(50) NOT NULL COMMENT '姓名',
    dept_id    INT NOT NULL COMMENT '所属院系',
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (teacher_id),
    KEY idx_teacher_dept (dept_id),
    CONSTRAINT fk_teacher_dept FOREIGN KEY (dept_id)
        REFERENCES department(dept_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB COMMENT='教师';

CREATE TABLE student (
    student_id     VARCHAR(20)  NOT NULL COMMENT '学号',
    name           VARCHAR(50)  NOT NULL COMMENT '姓名',
    id_card        VARCHAR(18)  NOT NULL COMMENT '身份证号',
    dormitory      VARCHAR(50)  NULL COMMENT '宿舍',
    address        VARCHAR(255) NULL COMMENT '家庭地址',
    phone          VARCHAR(20)  NULL COMMENT '电话',
    birthday       DATE NULL COMMENT '出生日期',
    gender         VARCHAR(10) NULL COMMENT '性别',
    grade_year     INT NOT NULL COMMENT '年级',
    major_id       INT NOT NULL COMMENT '专业',
    major_dept_id  INT NOT NULL COMMENT '主修院系',
    minor_dept_id  INT NULL COMMENT '辅修院系',
    degree_level   VARCHAR(20) NOT NULL COMMENT '学位等级',
    earned_credits INT NOT NULL DEFAULT 0 COMMENT '已修学分',
    password_hash  VARCHAR(128) NOT NULL COMMENT '密码哈希, 不存明文',
    created_at     TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at     TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (student_id),
    UNIQUE KEY uk_student_id_card (id_card),
    KEY idx_student_major (major_id),
    KEY idx_student_major_dept (major_dept_id),
    KEY idx_student_minor_dept (minor_dept_id),
    CONSTRAINT fk_student_major FOREIGN KEY (major_id)
        REFERENCES major(major_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_student_major_dept FOREIGN KEY (major_dept_id)
        REFERENCES department(dept_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_student_minor_dept FOREIGN KEY (minor_dept_id)
        REFERENCES department(dept_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_student_gender CHECK (gender IS NULL OR gender IN ('男','女','M','F','male','female','other')),
    CONSTRAINT chk_student_grade_year CHECK (grade_year BETWEEN 1900 AND 2200),
    CONSTRAINT chk_student_degree CHECK (degree_level IN ('本科','硕士','博士')),
    CONSTRAINT chk_student_earned_credits CHECK (earned_credits >= 0)
) ENGINE=InnoDB COMMENT='学生';

CREATE TABLE teacher_course (
    teacher_id VARCHAR(20) NOT NULL,
    course_id  VARCHAR(20) NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (teacher_id, course_id),
    KEY idx_teacher_course_course (course_id),
    CONSTRAINT fk_teacher_course_teacher FOREIGN KEY (teacher_id)
        REFERENCES teacher(teacher_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_teacher_course_course FOREIGN KEY (course_id)
        REFERENCES course(course_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB COMMENT='教师-课程多对多关系';

CREATE TABLE grade (
    student_id VARCHAR(20) NOT NULL,
    course_id  VARCHAR(20) NOT NULL,
    semester   VARCHAR(20) NOT NULL COMMENT '学期',
    score      DECIMAL(5,2) NOT NULL COMMENT '分数',
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (student_id, course_id, semester),
    KEY idx_grade_course (course_id),
    KEY idx_grade_student (student_id),
    CONSTRAINT fk_grade_student FOREIGN KEY (student_id)
        REFERENCES student(student_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_grade_course FOREIGN KEY (course_id)
        REFERENCES course(course_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_grade_score CHECK (score BETWEEN 0 AND 100)
) ENGINE=InnoDB COMMENT='成绩';

CREATE OR REPLACE VIEW v_course_list AS
SELECT
    c.course_id,
    c.course_name,
    c.hours,
    c.credits,
    c.degree_level,
    c.dept_id,
    d.dept_code,
    d.dept_name AS offering_department
FROM course c
JOIN department d ON d.dept_id = c.dept_id;

CREATE OR REPLACE VIEW v_student_detail AS
SELECT
    s.student_id,
    s.name,
    s.id_card,
    s.dormitory,
    s.address,
    s.phone,
    s.birthday,
    s.gender,
    s.grade_year,
    s.major_id,
    m.major_name,
    s.major_dept_id,
    md.dept_name AS major_department,
    s.minor_dept_id,
    nd.dept_name AS minor_department,
    s.degree_level,
    s.earned_credits
FROM student s
JOIN major m ON m.major_id = s.major_id
JOIN department md ON md.dept_id = s.major_dept_id
LEFT JOIN department nd ON nd.dept_id = s.minor_dept_id;

CREATE OR REPLACE VIEW v_teacher_course AS
SELECT
    tc.teacher_id,
    t.name AS teacher_name,
    tc.course_id,
    c.course_name,
    c.credits,
    d.dept_name AS offering_department
FROM teacher_course tc
JOIN teacher t ON t.teacher_id = tc.teacher_id
JOIN course c ON c.course_id = tc.course_id
JOIN department d ON d.dept_id = c.dept_id;

CREATE OR REPLACE VIEW v_grade_detail AS
SELECT
    g.student_id,
    s.name AS student_name,
    g.course_id,
    c.course_name,
    c.credits,
    g.semester,
    g.score,
    CASE WHEN g.score >= 60 THEN '通过' ELSE '未通过' END AS pass_status,
    d.dept_name AS offering_department
FROM grade g
JOIN student s ON s.student_id = g.student_id
JOIN course c ON c.course_id = g.course_id
JOIN department d ON d.dept_id = c.dept_id;

CREATE OR REPLACE VIEW v_grade_statistics_overall AS
SELECT
    COUNT(*) AS total_records,
    ROUND(AVG(score), 2) AS avg_score,
    MIN(score) AS min_score,
    MAX(score) AS max_score,
    SUM(CASE WHEN score >= 60 THEN 1 ELSE 0 END) AS pass_count,
    SUM(CASE WHEN score < 60 THEN 1 ELSE 0 END) AS fail_count
FROM grade;

CREATE OR REPLACE VIEW v_grade_statistics_by_course AS
SELECT
    g.course_id,
    c.course_name,
    COUNT(*) AS total_records,
    ROUND(AVG(g.score), 2) AS avg_score,
    MIN(g.score) AS min_score,
    MAX(g.score) AS max_score,
    SUM(CASE WHEN g.score >= 60 THEN 1 ELSE 0 END) AS pass_count,
    SUM(CASE WHEN g.score < 60 THEN 1 ELSE 0 END) AS fail_count
FROM grade g
JOIN course c ON c.course_id = g.course_id
GROUP BY g.course_id, c.course_name;

DELIMITER //

CREATE PROCEDURE sp_recalc_student_credits(IN p_student_id VARCHAR(20))
BEGIN
    UPDATE student s
    SET earned_credits = (
        SELECT COALESCE(SUM(c.credits), 0)
        FROM course c
        JOIN (
            SELECT course_id, MAX(score) AS max_score
            FROM grade
            WHERE student_id = p_student_id
            GROUP BY course_id
        ) g ON g.course_id = c.course_id
        WHERE g.max_score >= 60
    )
    WHERE s.student_id = p_student_id;
END//

CREATE PROCEDURE sp_create_department(
    IN p_dept_code VARCHAR(20),
    IN p_dept_name VARCHAR(100),
    IN p_office_location VARCHAR(255),
    IN p_phone VARCHAR(20)
)
BEGIN
    DECLARE v_code VARCHAR(20);
    DECLARE v_next INT;

    IF p_dept_code IS NULL OR p_dept_code = '' THEN
        SELECT COALESCE(MAX(CAST(SUBSTRING(dept_code, 2) AS UNSIGNED)), 0) + 1
        INTO v_next
        FROM department
        WHERE dept_code REGEXP '^D[0-9]+$';
        SET v_code = CONCAT('D', LPAD(v_next, 3, '0'));
    ELSE
        SET v_code = p_dept_code;
    END IF;

    INSERT INTO department(dept_code, dept_name, office_location, phone)
    VALUES(v_code, p_dept_name, p_office_location, p_phone);
END//

CREATE PROCEDURE sp_update_department(
    IN p_dept_id INT,
    IN p_dept_code VARCHAR(20),
    IN p_dept_name VARCHAR(100),
    IN p_office_location VARCHAR(255),
    IN p_phone VARCHAR(20)
)
BEGIN
    UPDATE department
    SET dept_code = COALESCE(NULLIF(p_dept_code, ''), dept_code),
        dept_name = p_dept_name,
        office_location = p_office_location,
        phone = p_phone
    WHERE dept_id = p_dept_id;

    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Department not found';
    END IF;
END//

CREATE PROCEDURE sp_delete_department(IN p_dept_id INT)
BEGIN
    IF EXISTS (SELECT 1 FROM major WHERE dept_id = p_dept_id)
       OR EXISTS (SELECT 1 FROM course WHERE dept_id = p_dept_id)
       OR EXISTS (SELECT 1 FROM teacher WHERE dept_id = p_dept_id)
       OR EXISTS (SELECT 1 FROM student WHERE major_dept_id = p_dept_id OR minor_dept_id = p_dept_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Department is referenced and cannot be deleted';
    END IF;

    DELETE FROM department WHERE dept_id = p_dept_id;
END//

CREATE PROCEDURE sp_create_major(
    IN p_major_name VARCHAR(100),
    IN p_dept_id INT,
    IN p_required_credits_bachelor INT,
    IN p_required_credits_master INT
)
BEGIN
    INSERT INTO major(major_name, dept_id, required_credits_bachelor, required_credits_master)
    VALUES(p_major_name, p_dept_id, p_required_credits_bachelor, p_required_credits_master);
END//

CREATE PROCEDURE sp_update_major(
    IN p_major_id INT,
    IN p_major_name VARCHAR(100),
    IN p_dept_id INT,
    IN p_required_credits_bachelor INT,
    IN p_required_credits_master INT
)
BEGIN
    UPDATE major
    SET major_name = p_major_name,
        dept_id = p_dept_id,
        required_credits_bachelor = p_required_credits_bachelor,
        required_credits_master = p_required_credits_master
    WHERE major_id = p_major_id;

    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Major not found';
    END IF;
END//

CREATE PROCEDURE sp_delete_major(IN p_major_id INT)
BEGIN
    IF EXISTS (SELECT 1 FROM student WHERE major_id = p_major_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Major is referenced by students';
    END IF;

    DELETE FROM major WHERE major_id = p_major_id;
END//

CREATE PROCEDURE sp_create_course(
    IN p_course_id VARCHAR(20),
    IN p_course_name VARCHAR(100),
    IN p_description TEXT,
    IN p_hours INT,
    IN p_credits INT,
    IN p_degree_level VARCHAR(20),
    IN p_dept_id INT
)
BEGIN
    DECLARE v_course_id VARCHAR(20);
    DECLARE v_next INT;

    IF p_course_id IS NULL OR p_course_id = '' THEN
        SELECT COALESCE(MAX(CAST(SUBSTRING(course_id, 2) AS UNSIGNED)), 0) + 1
        INTO v_next
        FROM course
        WHERE course_id REGEXP '^C[0-9]+$';
        SET v_course_id = CONCAT('C', LPAD(v_next, 3, '0'));
    ELSE
        SET v_course_id = p_course_id;
    END IF;

    INSERT INTO course(course_id, course_name, description, hours, credits, degree_level, dept_id)
    VALUES(v_course_id, p_course_name, p_description, p_hours, p_credits, p_degree_level, p_dept_id);
END//

CREATE PROCEDURE sp_update_course(
    IN p_course_id VARCHAR(20),
    IN p_course_name VARCHAR(100),
    IN p_description TEXT,
    IN p_hours INT,
    IN p_credits INT,
    IN p_degree_level VARCHAR(20),
    IN p_dept_id INT
)
BEGIN
    UPDATE course
    SET course_name = p_course_name,
        description = p_description,
        hours = p_hours,
        credits = p_credits,
        degree_level = p_degree_level,
        dept_id = p_dept_id
    WHERE course_id = p_course_id;

    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Course not found';
    END IF;
END//

CREATE PROCEDURE sp_delete_course(IN p_course_id VARCHAR(20))
BEGIN
    IF EXISTS (SELECT 1 FROM grade WHERE course_id = p_course_id)
       OR EXISTS (SELECT 1 FROM teacher_course WHERE course_id = p_course_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Course is referenced and cannot be deleted';
    END IF;

    DELETE FROM course WHERE course_id = p_course_id;
END//

CREATE PROCEDURE sp_create_teacher(
    IN p_teacher_id VARCHAR(20),
    IN p_name VARCHAR(50),
    IN p_dept_id INT
)
BEGIN
    INSERT INTO teacher(teacher_id, name, dept_id)
    VALUES(p_teacher_id, p_name, p_dept_id);
END//

CREATE PROCEDURE sp_update_teacher(
    IN p_teacher_id VARCHAR(20),
    IN p_name VARCHAR(50),
    IN p_dept_id INT
)
BEGIN
    UPDATE teacher
    SET name = p_name,
        dept_id = p_dept_id
    WHERE teacher_id = p_teacher_id;

    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Teacher not found';
    END IF;
END//

CREATE PROCEDURE sp_delete_teacher(IN p_teacher_id VARCHAR(20))
BEGIN
    IF EXISTS (SELECT 1 FROM teacher_course WHERE teacher_id = p_teacher_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Teacher is referenced by teacher_course';
    END IF;

    DELETE FROM teacher WHERE teacher_id = p_teacher_id;
END//

CREATE PROCEDURE sp_assign_teacher_course(
    IN p_teacher_id VARCHAR(20),
    IN p_course_id VARCHAR(20)
)
BEGIN
    INSERT INTO teacher_course(teacher_id, course_id)
    VALUES(p_teacher_id, p_course_id);
END//

CREATE PROCEDURE sp_remove_teacher_course(
    IN p_teacher_id VARCHAR(20),
    IN p_course_id VARCHAR(20)
)
BEGIN
    DELETE FROM teacher_course
    WHERE teacher_id = p_teacher_id AND course_id = p_course_id;
END//

CREATE PROCEDURE sp_create_student(
    IN p_student_id VARCHAR(20),
    IN p_name VARCHAR(50),
    IN p_id_card VARCHAR(18),
    IN p_dormitory VARCHAR(50),
    IN p_address VARCHAR(255),
    IN p_phone VARCHAR(20),
    IN p_birthday DATE,
    IN p_gender VARCHAR(10),
    IN p_grade_year INT,
    IN p_major_id INT,
    IN p_major_dept_id INT,
    IN p_minor_dept_id INT,
    IN p_degree_level VARCHAR(20),
    IN p_password VARCHAR(128)
)
BEGIN
    INSERT INTO student(
        student_id, name, id_card, dormitory, address, phone, birthday, gender,
        grade_year, major_id, major_dept_id, minor_dept_id, degree_level,
        earned_credits, password_hash
    )
    VALUES(
        p_student_id, p_name, p_id_card, p_dormitory, p_address, p_phone,
        p_birthday, p_gender, p_grade_year, p_major_id, p_major_dept_id,
        p_minor_dept_id, p_degree_level, 0, SHA2(CONCAT(p_password, ':student-grade'), 256)
    );
END//

CREATE PROCEDURE sp_update_student(
    IN p_student_id VARCHAR(20),
    IN p_name VARCHAR(50),
    IN p_id_card VARCHAR(18),
    IN p_dormitory VARCHAR(50),
    IN p_address VARCHAR(255),
    IN p_phone VARCHAR(20),
    IN p_birthday DATE,
    IN p_gender VARCHAR(10),
    IN p_grade_year INT,
    IN p_major_id INT,
    IN p_major_dept_id INT,
    IN p_minor_dept_id INT,
    IN p_degree_level VARCHAR(20),
    IN p_password VARCHAR(128)
)
BEGIN
    UPDATE student
    SET name = p_name,
        id_card = p_id_card,
        dormitory = p_dormitory,
        address = p_address,
        phone = p_phone,
        birthday = p_birthday,
        gender = p_gender,
        grade_year = p_grade_year,
        major_id = p_major_id,
        major_dept_id = p_major_dept_id,
        minor_dept_id = p_minor_dept_id,
        degree_level = p_degree_level,
        password_hash = CASE
            WHEN p_password IS NULL OR p_password = '' THEN password_hash
            ELSE SHA2(CONCAT(p_password, ':student-grade'), 256)
        END
    WHERE student_id = p_student_id;

    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Student not found';
    END IF;
END//

CREATE PROCEDURE sp_delete_student(IN p_student_id VARCHAR(20))
BEGIN
    IF EXISTS (SELECT 1 FROM grade WHERE student_id = p_student_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Student has grades and cannot be deleted';
    END IF;

    DELETE FROM student WHERE student_id = p_student_id;
END//

CREATE PROCEDURE sp_upsert_grade(
    IN p_student_id VARCHAR(20),
    IN p_course_id VARCHAR(20),
    IN p_semester VARCHAR(20),
    IN p_score DECIMAL(5,2)
)
BEGIN
    INSERT INTO grade(student_id, course_id, semester, score)
    VALUES(p_student_id, p_course_id, p_semester, p_score)
    ON DUPLICATE KEY UPDATE
        score = VALUES(score),
        updated_at = CURRENT_TIMESTAMP;
END//

CREATE PROCEDURE sp_delete_grade(
    IN p_student_id VARCHAR(20),
    IN p_course_id VARCHAR(20),
    IN p_semester VARCHAR(20)
)
BEGIN
    DELETE FROM grade
    WHERE student_id = p_student_id
      AND course_id = p_course_id
      AND semester = p_semester;
END//

-- ---------------------------------------------------------------------------
-- 触发器: 成绩变化后自动重算已修学分
-- ---------------------------------------------------------------------------
CREATE TRIGGER trg_grade_ai_recalc_credits
AFTER INSERT ON grade
FOR EACH ROW
BEGIN
    CALL sp_recalc_student_credits(NEW.student_id);
END//

CREATE TRIGGER trg_grade_au_recalc_credits
AFTER UPDATE ON grade
FOR EACH ROW
BEGIN
    CALL sp_recalc_student_credits(NEW.student_id);
    IF OLD.student_id <> NEW.student_id THEN
        CALL sp_recalc_student_credits(OLD.student_id);
    END IF;
END//

CREATE TRIGGER trg_grade_ad_recalc_credits
AFTER DELETE ON grade
FOR EACH ROW
BEGIN
    CALL sp_recalc_student_credits(OLD.student_id);
END//

DELIMITER ;