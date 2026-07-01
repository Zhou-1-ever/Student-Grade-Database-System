-- ============================================================================
-- FastAPI 核心接口 Schema - 学生成绩数据库 7 表版
-- 适用于项目根目录的 student_grade_backend.py
-- MySQL 8.0+, InnoDB, utf8mb4
-- ============================================================================

CREATE DATABASE IF NOT EXISTS student_grade_db
  DEFAULT CHARACTER SET utf8mb4
  DEFAULT COLLATE utf8mb4_0900_ai_ci;
USE student_grade_db;

SET FOREIGN_KEY_CHECKS = 0;
DROP TRIGGER IF EXISTS trg_grade_after_insert;
DROP TRIGGER IF EXISTS trg_grade_after_update;
DROP TRIGGER IF EXISTS trg_grade_after_delete;
DROP PROCEDURE IF EXISTS recalc_student_credits;
DROP TABLE IF EXISTS grade;
DROP TABLE IF EXISTS teacher_course;
DROP TABLE IF EXISTS student;
DROP TABLE IF EXISTS course;
DROP TABLE IF EXISTS teacher;
DROP TABLE IF EXISTS major;
DROP TABLE IF EXISTS department;
SET FOREIGN_KEY_CHECKS = 1;

-- 1. 院系
CREATE TABLE department (
    dept_id          INT NOT NULL AUTO_INCREMENT,
    dept_code        VARCHAR(20)  NOT NULL,
    dept_name        VARCHAR(100) NOT NULL,
    office_location  VARCHAR(255),
    phone            VARCHAR(20),
    PRIMARY KEY (dept_id),
    UNIQUE KEY uk_department_code (dept_code),
    UNIQUE KEY uk_department_name (dept_name)
) ENGINE=InnoDB COMMENT='院系';

-- 2. 专业
CREATE TABLE major (
    major_id                  INT NOT NULL AUTO_INCREMENT,
    major_name                VARCHAR(100) NOT NULL,
    dept_id                   INT NOT NULL,
    required_credits_bachelor INT NOT NULL DEFAULT 0,
    required_credits_master   INT NOT NULL DEFAULT 0,
    PRIMARY KEY (major_id),
    KEY idx_major_dept (dept_id),
    CONSTRAINT fk_major_dept FOREIGN KEY (dept_id)
        REFERENCES department(dept_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_major_bachelor_credits CHECK (required_credits_bachelor >= 0),
    CONSTRAINT chk_major_master_credits CHECK (required_credits_master >= 0)
) ENGINE=InnoDB COMMENT='专业';

-- 3. 课程
CREATE TABLE course (
    course_id     VARCHAR(20)  NOT NULL,
    course_name   VARCHAR(100) NOT NULL,
    description   TEXT,
    hours         INT NOT NULL DEFAULT 0,
    credits       INT NOT NULL DEFAULT 0,
    degree_level  VARCHAR(20) NOT NULL,
    dept_id       INT NOT NULL,
    PRIMARY KEY (course_id),
    KEY idx_course_dept (dept_id),
    CONSTRAINT fk_course_dept FOREIGN KEY (dept_id)
        REFERENCES department(dept_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_course_hours CHECK (hours >= 0),
    CONSTRAINT chk_course_credits CHECK (credits >= 0),
    CONSTRAINT chk_course_degree CHECK (degree_level IN ('本科','硕士','博士'))
) ENGINE=InnoDB COMMENT='课程';

-- 4. 教师
CREATE TABLE teacher (
    teacher_id  VARCHAR(20) NOT NULL,
    name        VARCHAR(50) NOT NULL,
    dept_id     INT NOT NULL,
    PRIMARY KEY (teacher_id),
    KEY idx_teacher_dept (dept_id),
    CONSTRAINT fk_teacher_dept FOREIGN KEY (dept_id)
        REFERENCES department(dept_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB COMMENT='教师';

-- 5. 学生
CREATE TABLE student (
    student_id     VARCHAR(20)  NOT NULL,
    name           VARCHAR(50)  NOT NULL,
    id_card        VARCHAR(18)  NOT NULL,
    dormitory      VARCHAR(50),
    address        VARCHAR(255),
    phone          VARCHAR(20),
    birthday       DATE,
    gender         VARCHAR(10),
    grade_year     INT NOT NULL,
    major_id       INT NOT NULL,
    major_dept_id  INT NOT NULL,
    minor_dept_id  INT NULL,
    degree_level   VARCHAR(20) NOT NULL,
    earned_credits INT NOT NULL DEFAULT 0,
    password       VARCHAR(128) NOT NULL COMMENT '保存 PBKDF2 哈希, 不保存明文',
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

-- 6. 教师-课程，多对多
CREATE TABLE teacher_course (
    teacher_id VARCHAR(20) NOT NULL,
    course_id  VARCHAR(20) NOT NULL,
    PRIMARY KEY (teacher_id, course_id),
    KEY idx_teacher_course_course (course_id),
    CONSTRAINT fk_teacher_course_teacher FOREIGN KEY (teacher_id)
        REFERENCES teacher(teacher_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_teacher_course_course FOREIGN KEY (course_id)
        REFERENCES course(course_id) ON DELETE RESTRICT ON UPDATE CASCADE
) ENGINE=InnoDB COMMENT='教师-课程关系';

-- 7. 成绩，学生-课程多对多关系的业务实体
CREATE TABLE grade (
    student_id VARCHAR(20) NOT NULL,
    course_id  VARCHAR(20) NOT NULL,
    semester   VARCHAR(20) NOT NULL,
    score      DECIMAL(5,2) NOT NULL,
    PRIMARY KEY (student_id, course_id, semester),
    KEY idx_grade_course (course_id),
    KEY idx_grade_student (student_id),
    CONSTRAINT fk_grade_student FOREIGN KEY (student_id)
        REFERENCES student(student_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_grade_course FOREIGN KEY (course_id)
        REFERENCES course(course_id) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_grade_score CHECK (score BETWEEN 0 AND 100)
) ENGINE=InnoDB COMMENT='成绩';

DELIMITER //

CREATE PROCEDURE recalc_student_credits(IN p_student_id VARCHAR(20))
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

CREATE TRIGGER trg_grade_after_insert
AFTER INSERT ON grade
FOR EACH ROW
BEGIN
    CALL recalc_student_credits(NEW.student_id);
END//

CREATE TRIGGER trg_grade_after_update
AFTER UPDATE ON grade
FOR EACH ROW
BEGIN
    CALL recalc_student_credits(NEW.student_id);
    IF OLD.student_id <> NEW.student_id THEN
        CALL recalc_student_credits(OLD.student_id);
    END IF;
END//

CREATE TRIGGER trg_grade_after_delete
AFTER DELETE ON grade
FOR EACH ROW
BEGIN
    CALL recalc_student_credits(OLD.student_id);
END//

DELIMITER ;
