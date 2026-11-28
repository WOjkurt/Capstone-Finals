using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Api.Migrations
{
    /// <inheritdoc />
    public partial class AddLeavingState : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<Guid>(
                name: "LeftByUserID",
                table: "UserDetails",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "LeftFor",
                table: "UserDetails",
                type: "character varying(200)",
                maxLength: 200,
                nullable: true);

            migrationBuilder.AddColumn<DateOnly>(
                name: "LeftOn",
                table: "UserDetails",
                type: "date",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "LeftReason",
                table: "UserDetails",
                type: "character varying(30)",
                maxLength: 30,
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "LeftByUserID",
                table: "UserDetails");

            migrationBuilder.DropColumn(
                name: "LeftFor",
                table: "UserDetails");

            migrationBuilder.DropColumn(
                name: "LeftOn",
                table: "UserDetails");

            migrationBuilder.DropColumn(
                name: "LeftReason",
                table: "UserDetails");
        }
    }
}
