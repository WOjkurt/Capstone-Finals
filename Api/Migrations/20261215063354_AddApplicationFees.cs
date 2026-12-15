using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Api.Migrations
{
    /// <inheritdoc />
    public partial class AddApplicationFees : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "ApplicantFirstname",
                table: "EnrollmentApplications",
                type: "character varying(100)",
                maxLength: 100,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "ApplicantLastname",
                table: "EnrollmentApplications",
                type: "character varying(100)",
                maxLength: 100,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "UnpaidFeeReason",
                table: "EnrollmentApplications",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);

            migrationBuilder.CreateTable(
                name: "ApplicationFees",
                columns: table => new
                {
                    ApplicationID = table.Column<Guid>(type: "uuid", nullable: false),
                    RecordedByUserID = table.Column<Guid>(type: "uuid", nullable: false),
                    RecordedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_ApplicationFees", x => x.ApplicationID);
                    table.ForeignKey(
                        name: "FK_ApplicationFees_EnrollmentApplications_ApplicationID",
                        column: x => x.ApplicationID,
                        principalTable: "EnrollmentApplications",
                        principalColumn: "ApplicationID",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_ApplicationFees_Users_RecordedByUserID",
                        column: x => x.RecordedByUserID,
                        principalTable: "Users",
                        principalColumn: "UserID",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_ApplicationFees_RecordedByUserID",
                table: "ApplicationFees",
                column: "RecordedByUserID");

            // Applicants already waiting for an account: Accounting sees them by this name.
            migrationBuilder.Sql("""
                UPDATE "EnrollmentApplications" ea
                SET "ApplicantFirstname" = left(f."FirstName", 100), "ApplicantLastname" = left(f."LastName", 100)
                FROM "EnrollmentForms" f
                WHERE f."ApplicationID" = ea."ApplicationID"
                  AND ea."StudentUserID" IS NULL
                  AND ea."ApplicantLastname" IS NULL;
                """);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "ApplicationFees");

            migrationBuilder.DropColumn(
                name: "ApplicantFirstname",
                table: "EnrollmentApplications");

            migrationBuilder.DropColumn(
                name: "ApplicantLastname",
                table: "EnrollmentApplications");

            migrationBuilder.DropColumn(
                name: "UnpaidFeeReason",
                table: "EnrollmentApplications");
        }
    }
}
