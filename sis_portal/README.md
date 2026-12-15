# DBTC-Cebu portal

One website for every role. Everybody signs in on the same page; `GET /api/Me` returns the
permissions their role holds (`Api/Auth/Permissions.cs`), and the menu shows only those pages.

| Folder | What it is |
|---|---|
| `lib/` | Sign in, sign up, verify email, and choosing the area for a role |
| `packages/registrar` | Registrar, Admin and Accounting pages |
| `packages/college_head` | College Head pages; Teaching staff and Assign teachers also show for an Admin |
| `packages/teacher` | Teacher and Program Head pages |
| `packages/student` | Student pages, and the public enrollment form |
| `redirect/` | The page for the old addresses (app3, app4, app5) |

Each area is downloaded only when somebody who uses it signs in.

## Run it

```sh
flutter run -d chrome --web-port 8080
```

## Build it for the server

```sh
./build_web.sh
```

Deploy `build/web`. Use the script rather than `flutter build web`: it also stops browsers mixing an
old build with a new one, and checks that printing made it into the build.

## Test it

Run `flutter test` here and in each folder under `packages/`.

## Add a page

1. Add its permission to `Api/Auth/Permissions.cs` and give it to the roles that need it.
2. Add the menu item, with that permission, in the package's `lib/views/main_layout_view.dart`.
3. Protect its API endpoints by role. The menu only hides pages; the API is what refuses.

The API address is in each package's `lib/config/api_config.dart`. All four must match, and a test
checks that they do.
