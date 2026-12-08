-- Add OBSERVER role to Role enum for Read-Only, Web-Only Observer accounts
ALTER TYPE "Role" ADD VALUE IF NOT EXISTS 'OBSERVER';
