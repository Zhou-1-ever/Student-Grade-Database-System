USE student_grade_sql_mode;

CALL sp_create_department('CS', '计算机学院', 'A楼301', '010-10000001');
CALL sp_create_department('MATH', '数学科学学院', 'B楼201', '010-10000002');
CALL sp_create_department('EE', '信息科学与工程学院', 'C楼501', '010-10000003');

CALL sp_create_major('软件工程', 1, 140, 36);
CALL sp_create_major('计算机科学与技术', 1, 145, 36);
CALL sp_create_major('应用数学', 2, 135, 34);

CALL sp_create_course('C001', '数据库系统', '关系模型、SQL、事务与数据库设计', 64, 4, '本科', 1);
CALL sp_create_course('C002', '数据结构', '线性表、树、图与算法基础', 64, 4, '本科', 1);
CALL sp_create_course('C003', '高等数学', '微积分与线性代数基础', 80, 5, '本科', 2);
CALL sp_create_course('C004', '计算机网络', '网络体系结构与协议分析', 48, 3, '本科', 3);

CALL sp_create_teacher('T001', '张老师', 1);
CALL sp_create_teacher('T002', '李老师', 2);
CALL sp_create_teacher('T003', '王老师', 3);

CALL sp_assign_teacher_course('T001', 'C001');
CALL sp_assign_teacher_course('T001', 'C002');
CALL sp_assign_teacher_course('T002', 'C003');
CALL sp_assign_teacher_course('T003', 'C004');

CALL sp_create_student(
    'S001', '李同学', '110101200501010011', '9号楼302',
    '北京市海淀区', '13800000000', '2005-01-01', '男',
    2023, 1, 1, NULL, '本科', '123456'
);

CALL sp_create_student(
    'S002', '王同学', '110101200502020022', '8号楼201',
    '上海市杨浦区', '13900000000', '2005-02-02', '女',
    2023, 2, 1, 2, '本科', '123456'
);

CALL sp_create_student(
    'S003', '赵同学', '110101200503030033', '6号楼105',
    '浙江省杭州市', '13700000000', '2005-03-03', '男',
    2024, 3, 2, 1, '本科', '123456'
);

CALL sp_upsert_grade('S001', 'C001', '2025-Fall', 92);
CALL sp_upsert_grade('S001', 'C002', '2025-Fall', 85);
CALL sp_upsert_grade('S001', 'C003', '2025-Fall', 58);
CALL sp_upsert_grade('S002', 'C001', '2025-Fall', 76);
CALL sp_upsert_grade('S002', 'C003', '2025-Fall', 88);
CALL sp_upsert_grade('S003', 'C003', '2025-Fall', 91);
CALL sp_upsert_grade('S003', 'C004', '2025-Fall', 67);

SELECT * FROM v_course_list;
SELECT * FROM v_student_detail;
SELECT * FROM v_grade_detail;
SELECT * FROM v_grade_statistics_overall;
SELECT * FROM v_grade_statistics_by_course;
