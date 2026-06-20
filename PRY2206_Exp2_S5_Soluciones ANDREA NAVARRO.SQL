SET SERVEROUTPUT ON;

VARIABLE b_periodo VARCHAR2(6);
VARIABLE b_limite NUMBER;

EXEC :b_periodo := '062021';
EXEC :b_limite := 250000;

DECLARE
    TYPE t_porcentajes IS VARRAY(5) OF NUMBER;
    v_por_movil t_porcentajes := t_porcentajes(2,4,5,7,9);

    v_fecha_inicio DATE;
    v_fecha_fin DATE;
    v_mes NUMBER;
    v_anio NUMBER;
    v_periodo NUMBER;

    v_nro_asesorias NUMBER;
    v_monto_honorarios NUMBER;
    v_movil_extra NUMBER;
    v_asig_tipocont NUMBER;
    v_asig_profesion NUMBER;
    v_total_asignaciones NUMBER;
    v_incentivo NUMBER;
    v_por_prof NUMBER;
    v_error VARCHAR2(300);

    e_supera_limite EXCEPTION;

    CURSOR c_profesionales IS
        SELECT p.numrun_prof,
               p.dvrun_prof,
               p.nombre,
               p.appaterno,
               p.apmaterno,
               p.sueldo,
               p.cod_profesion,
               pr.nombre_profesion,
               c.nom_comuna,
               p.cod_tpcontrato
        FROM profesional p
        JOIN profesion pr ON p.cod_profesion = pr.cod_profesion
        JOIN comuna c ON p.cod_comuna = c.cod_comuna
        ORDER BY pr.nombre_profesion, p.appaterno, p.nombre;

BEGIN
    v_fecha_inicio := TO_DATE(:b_periodo, 'MMYYYY');
    v_fecha_fin := LAST_DAY(v_fecha_inicio);
    v_mes := TO_NUMBER(TO_CHAR(v_fecha_inicio, 'MM'));
    v_anio := TO_NUMBER(TO_CHAR(v_fecha_inicio, 'YYYY'));
    v_periodo := TO_NUMBER(TO_CHAR(v_fecha_inicio, 'YYYYMM'));

    EXECUTE IMMEDIATE 'TRUNCATE TABLE detalle_asignacion_mes';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE resumen_mes_profesion';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE errores_proceso';

    BEGIN
        EXECUTE IMMEDIATE 'DROP SEQUENCE sq_error';
    EXCEPTION
        WHEN OTHERS THEN
            NULL;
    END;

    EXECUTE IMMEDIATE 'CREATE SEQUENCE sq_error START WITH 1 INCREMENT BY 1';

    FOR reg IN c_profesionales LOOP

        v_nro_asesorias := 0;
        v_monto_honorarios := 0;
        v_movil_extra := 0;
        v_asig_tipocont := 0;
        v_asig_profesion := 0;
        v_total_asignaciones := 0;
        v_incentivo := 0;
        v_por_prof := 0;

        SELECT COUNT(*), NVL(SUM(honorario),0)
        INTO v_nro_asesorias, v_monto_honorarios
        FROM asesoria
        WHERE numrun_prof = reg.numrun_prof
          AND inicio_asesoria BETWEEN v_fecha_inicio AND v_fecha_fin;

        IF UPPER(reg.nom_comuna) = 'SANTIAGO' AND v_monto_honorarios < 350000 THEN
            v_movil_extra := ROUND(v_monto_honorarios * v_por_movil(1) / 100);
        ELSIF UPPER(reg.nom_comuna) IN ('ÑUÑOA','NUNOA') THEN
            v_movil_extra := ROUND(v_monto_honorarios * v_por_movil(2) / 100);
        ELSIF UPPER(reg.nom_comuna) = 'LA REINA' AND v_monto_honorarios < 400000 THEN
            v_movil_extra := ROUND(v_monto_honorarios * v_por_movil(3) / 100);
        ELSIF UPPER(reg.nom_comuna) = 'LA FLORIDA' AND v_monto_honorarios < 800000 THEN
            v_movil_extra := ROUND(v_monto_honorarios * v_por_movil(4) / 100);
        ELSIF UPPER(reg.nom_comuna) = 'MACUL' AND v_monto_honorarios < 680000 THEN
            v_movil_extra := ROUND(v_monto_honorarios * v_por_movil(5) / 100);
        ELSE
            v_movil_extra := 0;
        END IF;

        SELECT incentivo
        INTO v_incentivo
        FROM tipo_contrato
        WHERE cod_tpcontrato = reg.cod_tpcontrato;

        v_asig_tipocont := ROUND(v_monto_honorarios * v_incentivo / 100);

        BEGIN
            SELECT asignacion
            INTO v_por_prof
            FROM porcentaje_profesion
            WHERE cod_profesion = reg.cod_profesion;

            v_asig_profesion := ROUND(reg.sueldo * v_por_prof / 100);

        EXCEPTION
            WHEN OTHERS THEN
                v_error := SQLERRM;
                v_asig_profesion := 0;

                INSERT INTO errores_proceso
                VALUES (
                    sq_error.NEXTVAL,
                    v_error,
                    'Error al obtener porcentaje de profesion ' || reg.cod_profesion
                );
        END;

        v_total_asignaciones := v_movil_extra + v_asig_tipocont + v_asig_profesion;

        BEGIN
            IF v_total_asignaciones > :b_limite THEN
                RAISE e_supera_limite;
            END IF;

        EXCEPTION
            WHEN e_supera_limite THEN
                INSERT INTO errores_proceso
                VALUES (
                    sq_error.NEXTVAL,
                    'Monto supera limite permitido',
                    'Profesional ' || reg.numrun_prof || ' supera el limite'
                );

                v_total_asignaciones := :b_limite;
        END;

        INSERT INTO detalle_asignacion_mes
        VALUES (
            v_mes,
            v_anio,
            reg.numrun_prof || '-' || reg.dvrun_prof,
            reg.nombre || ' ' || reg.appaterno || ' ' || reg.apmaterno,
            reg.nombre_profesion,
            v_nro_asesorias,
            ROUND(v_monto_honorarios),
            ROUND(v_movil_extra),
            ROUND(v_asig_tipocont),
            ROUND(v_asig_profesion),
            ROUND(v_total_asignaciones)
        );

    END LOOP;

    INSERT INTO resumen_mes_profesion
    SELECT v_periodo,
           profesion,
           SUM(nro_asesorias),
           SUM(monto_honorarios),
           SUM(monto_movil_extra),
           SUM(monto_asig_tipocont),
           SUM(monto_asig_profesion),
           SUM(monto_total_asignaciones)
    FROM detalle_asignacion_mes
    GROUP BY profesion
    ORDER BY profesion;

    COMMIT;

    DBMS_OUTPUT.PUT_LINE('Proceso terminado correctamente.');

END;
/

SELECT *
FROM detalle_asignacion_mes
ORDER BY profesion, nombre_profesional;

SELECT *
FROM resumen_mes_profesion
ORDER BY profesion;

SELECT *
FROM errores_proceso
ORDER BY error_id;
