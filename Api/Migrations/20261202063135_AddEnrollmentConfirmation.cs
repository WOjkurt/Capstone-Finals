using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Api.Migrations
{
    /// <inheritdoc />
    public partial class AddEnrollmentConfirmation : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "UQ_EnrollmentApplications_Student_Term",
                table: "EnrollmentApplications");

            migrationBuilder.AddColumn<DateTime>(
                name: "ConfirmedAt",
                table: "EnrollmentApplications",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "ConfirmedByUserID",
                table: "EnrollmentApplications",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "WithdrawnAt",
                table: "EnrollmentApplications",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "WithdrawnByUserID",
                table: "EnrollmentApplications",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "WithdrawnReason",
                table: "EnrollmentApplications",
                type: "text",
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_EnrollmentApplications_ConfirmedByUserID",
                table: "EnrollmentApplications",
                column: "ConfirmedByUserID");

            migrationBuilder.CreateIndex(
                name: "IX_EnrollmentApplications_WithdrawnByUserID",
                table: "EnrollmentApplications",
                column: "WithdrawnByUserID");

            migrationBuilder.CreateIndex(
                name: "UQ_EnrollmentApplications_Student_Term",
                table: "EnrollmentApplications",
                columns: new[] { "StudentUserID", "TermID" },
                unique: true,
                filter: "\"StudentUserID\" IS NOT NULL AND \"Status\" <> 3 AND \"Status\" <> 6");

            migrationBuilder.AddForeignKey(
                name: "FK_EnrollmentApplications_Users_ConfirmedByUserID",
                table: "EnrollmentApplications",
                column: "ConfirmedByUserID",
                principalTable: "Users",
                principalColumn: "UserID",
                onDelete: ReferentialAction.SetNull);

            migrationBuilder.AddForeignKey(
                name: "FK_EnrollmentApplications_Users_WithdrawnByUserID",
                table: "EnrollmentApplications",
                column: "WithdrawnByUserID",
                principalTable: "Users",
                principalColumn: "UserID",
                onDelete: ReferentialAction.SetNull);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_EnrollmentApplications_Users_ConfirmedByUserID",
                table: "EnrollmentApplications");

            migrationBuilder.DropForeignKey(
                name: "FK_EnrollmentApplications_Users_WithdrawnByUserID",
                table: "EnrollmentApplications");

            migrationBuilder.DropIndex(
                name: "IX_EnrollmentApplications_ConfirmedByUserID",
                table: "EnrollmentApplications");

            migrationBuilder.DropIndex(
                name: "IX_EnrollmentApplications_WithdrawnByUserID",
                table: "EnrollmentApplications");

            migrationBuilder.DropIndex(
                name: "UQ_EnrollmentApplications_Student_Term",
                table: "EnrollmentApplications");

            migrationBuilder.DropColumn(
                name: "ConfirmedAt",
                table: "EnrollmentApplications");

            migrationBuilder.DropColumn(
                name: "ConfirmedByUserID",
                table: "EnrollmentApplications");

            migrationBuilder.DropColumn(
                name: "WithdrawnAt",
                table: "EnrollmentApplications");

            migrationBuilder.DropColumn(
                name: "WithdrawnByUserID",
                table: "EnrollmentApplications");

            migrationBuilder.DropColumn(
                name: "WithdrawnReason",
                table: "EnrollmentApplications");

            migrationBuilder.CreateIndex(
                name: "UQ_EnrollmentApplications_Student_Term",
                table: "EnrollmentApplications",
                columns: new[] { "StudentUserID", "TermID" },
                unique: true,
                filter: "\"StudentUserID\" IS NOT NULL AND \"Status\" <> 3");
        }
    }
}
