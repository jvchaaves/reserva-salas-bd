-- =====================================================================
-- 00_roles.sql — executado pelo SUPERUSUÁRIO, uma vez por servidor
-- (o setup_db.sh só roda este arquivo se as roles ainda não existem)
-- =====================================================================
-- reservas_owner: dono do banco e de todos os objetos. NÃO é superusuário
--   (menor privilégio: as functions SECURITY DEFINER rodam com os poderes
--   dele, então ele não deve poder tudo).
-- app_reservas: usado pela aplicação. Só EXECUTE nas functions e SELECT
--   nas views (concedido em 05_seguranca.sql).
-- Senhas de DESENVOLVIMENTO.
-- =====================================================================
CREATE ROLE reservas_owner LOGIN PASSWORD 'owner_dev_123' NOSUPERUSER NOCREATEROLE NOCREATEDB;
CREATE ROLE app_reservas   LOGIN PASSWORD 'app_dev_123'   NOSUPERUSER NOCREATEROLE NOCREATEDB NOINHERIT;
