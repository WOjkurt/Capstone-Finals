using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Api.Migrations
{
    /// <inheritdoc />
    public partial class AddPaymentStatus : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "PaymentStatuses",
                columns: table => new
                {
                    PaymentStatusID = table.Column<Guid>(type: "uuid", nullable: false),
                    UserID = table.Column<Guid>(type: "uuid", nullable: false),
                    TermID = table.Column<Guid>(type: "uuid", nullable: false),
                    PaymentForm = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: true),
                    Plan = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: true),
                    EnrollmentFeePaid = table.Column<bool>(type: "boolean", nullable: false),
                    Note = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    RecordedByUserID = table.Column<Guid>(type: "uuid", nullable: false),
                    RecordedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_PaymentStatuses", x => x.PaymentStatusID);
                    table.ForeignKey(
                        name: "FK_PaymentStatuses_AcademicTerms_TermID",
                        column: x => x.TermID,
                        principalTable: "AcademicTerms",
                        principalColumn: "TermID",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_PaymentStatuses_Users_RecordedByUserID",
                        column: x => x.RecordedByUserID,
                        principalTable: "Users",
                        principalColumn: "UserID",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_PaymentStatuses_Users_UserID",
                        column: x => x.UserID,
                        principalTable: "Users",
                        principalColumn: "UserID",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_PaymentStatuses_RecordedByUserID",
                table: "PaymentStatuses",
                column: "RecordedByUserID");

            migrationBuilder.CreateIndex(
                name: "IX_PaymentStatuses_TermID",
                table: "PaymentStatuses",
                column: "TermID");

            migrationBuilder.CreateIndex(
                name: "UQ_PaymentStatuses_User_Term",
                table: "PaymentStatuses",
                columns: new[] { "UserID", "TermID" },
                unique: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "PaymentStatuses");
        }
    }
}
