using eBiblioteka.Api.Constants;
using eBiblioteka.Api.Data.Entities;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;

namespace eBiblioteka.Api.Data;

public static partial class DbSeeder
{
    public static async Task SeedAsync(IServiceProvider services)
    {
        var db = services.GetRequiredService<AppDbContext>();
        await db.Database.MigrateAsync();

        await SeedRolesAsync(services);
        await SeedLookupsAsync(db);
        await SeedUsersAsync(services, db);
        await SeedCatalogAsync(db);
        await SeedActivityAsync(db);
        await SeedNewsAsync(db);
    }

    private static async Task SeedUsersAsync(IServiceProvider services, AppDbContext db)
    {
        var userManager = services.GetRequiredService<UserManager<ApplicationUser>>();

        // Gradovi se čitaju tek kad treba kreirati korisnika (prvo pokretanje). Pokretanje API-ja ne smije zavisiti
        // od naziva u šifarniku: bibliotekar može preimenovati grad, pa se nepostojeći naziv zamjenjuje prvim gradom.
        NameMap? cities = null;
        async Task<int?> City(string name) => (cities ??= new NameMap(
            await db.Cities.ToDictionaryAsync(c => c.Name, c => c.Id)))[name];

        await CreateUserAsync(userManager, City, "desktop", "Bibliotekar", "Glavni", "CL-000000", "Mostar", Roles.Administrator);
        await CreateUserAsync(userManager, City, "mobile", "Lejla", "Hodžić", "CL-000001", "Mostar", Roles.Member);
        await CreateUserAsync(userManager, City, "maja", "Maja", "Perić", "CL-000002", "Sarajevo", Roles.Member);
        await CreateUserAsync(userManager, City, "adnan", "Adnan", "Kovač", "CL-000003", "Mostar", Roles.Member);
        await CreateUserAsync(userManager, City, "emir", "Emir", "Softić", "CL-000004", "Tuzla", Roles.Member);
        await CreateUserAsync(userManager, City, "amra", "Amra", "Begić", "CL-000005", "Sarajevo", Roles.Member);
        await CreateUserAsync(userManager, City, "tarik", "Tarik", "Delić", "CL-000006", "Banja Luka", Roles.Member);
        await CreateUserAsync(userManager, City, "sara", "Sara", "Marić", "CL-000007", "Mostar", Roles.Member);
    }

    private static async Task CreateUserAsync(
        UserManager<ApplicationUser> userManager,
        Func<string, Task<int?>> cityId,
        string userName,
        string firstName,
        string lastName,
        string membershipNumber,
        string cityName,
        string role)
    {
        // Prvo se provjerava postoji li korisnik: za postojećeg se gradovi uopšte ne čitaju.
        var existing = await userManager.FindByNameAsync(userName);
        if (existing != null)
        {
            // Baza kreirana prije dodavanja telefona: dopuni broj da demo podaci budu potpuni.
            if (existing.PhoneNumber == null)
            {
                existing.PhoneNumber = PhoneFor(membershipNumber);
                await userManager.UpdateAsync(existing);
            }

            return;
        }

        var city = await cityId(cityName);
        if (city == null)
        {
            // Bez ijednog grada demo korisnik se ne može kreirati, ali API se i dalje pokreće.
            return;
        }

        var user = new ApplicationUser
        {
            UserName = userName,
            Email = $"{userName}@ebiblioteka.local",
            EmailConfirmed = true,
            PhoneNumber = PhoneFor(membershipNumber),
            FirstName = firstName,
            LastName = lastName,
            MembershipNumber = membershipNumber,
            CityId = city.Value,
            CreatedAt = DateTime.UtcNow,
            ProfileImage = await ReadProfileImageAsync(userName)
        };

        var result = await userManager.CreateAsync(user, "test");
        if (!result.Succeeded)
        {
            var errors = string.Join(", ", result.Errors.Select(e => e.Description));
            throw new InvalidOperationException($"Neuspjelo kreiranje korisnika '{userName}': {errors}");
        }

        await userManager.AddToRoleAsync(user, role);
    }
    private static async Task<byte[]?> ReadProfileImageAsync(string userName)
    {
        var path = Path.Combine(AppContext.BaseDirectory, "SeedData", "Users", userName + ".png");
        return File.Exists(path) ? await File.ReadAllBytesAsync(path) : null;
    }

    // Pretraga šifarnika po nazivu za početne podatke: nepostojeći naziv (npr. preimenovan zapis)
    // daje prvi postojeći zapis umjesto greške, pa pokretanje API-ja ne zavisi od izmjena u šifarnicima.
    private sealed class NameMap
    {
        private readonly Dictionary<string, int> _ids;

        public NameMap(Dictionary<string, int> ids) => _ids = ids;

        public bool IsEmpty => _ids.Count == 0;

        public int? this[string name] =>
            _ids.TryGetValue(name, out var id) ? id : _ids.Count > 0 ? _ids.Values.Min() : null;
    }

    // Stalan (ponovljiv) izmišljen broj telefona izveden iz broja članske karte.
    private static string PhoneFor(string membershipNumber)
    {
        var digits = new string(membershipNumber.Where(char.IsDigit).ToArray());
        return "+38761" + digits.PadLeft(6, '0');
    }

    private static async Task SeedRolesAsync(IServiceProvider services)
    {
        var roleManager = services.GetRequiredService<RoleManager<IdentityRole<int>>>();

        foreach (var role in new[] { Roles.Administrator, Roles.Member })
        {
            if (!await roleManager.RoleExistsAsync(role))
            {
                await roleManager.CreateAsync(new IdentityRole<int>(role));
            }
        }
    }

    private static async Task SeedLookupsAsync(AppDbContext db)
    {
        if (await db.Countries.AnyAsync())
        {
            return;
        }

        db.Countries.AddRange(
            new Country { Name = "Bosna i Hercegovina" },
            new Country { Name = "Hrvatska" },
            new Country { Name = "Srbija" },
            new Country { Name = "Rusija" },
            new Country { Name = "Velika Britanija" },
            new Country { Name = "Kolumbija" },
            new Country { Name = "Njemačka" });
        await db.SaveChangesAsync();

        var countries = await db.Countries.ToDictionaryAsync(c => c.Name, c => c.Id);

        db.Cities.AddRange(
            new City { Name = "Mostar", CountryId = countries["Bosna i Hercegovina"] },
            new City { Name = "Sarajevo", CountryId = countries["Bosna i Hercegovina"] },
            new City { Name = "Tuzla", CountryId = countries["Bosna i Hercegovina"] },
            new City { Name = "Banja Luka", CountryId = countries["Bosna i Hercegovina"] },
            new City { Name = "Zagreb", CountryId = countries["Hrvatska"] },
            new City { Name = "Beograd", CountryId = countries["Srbija"] });

        db.Categories.AddRange(
            new Category { Name = "Roman" },
            new Category { Name = "Poezija" },
            new Category { Name = "Historija" },
            new Category { Name = "Nauka" },
            new Category { Name = "Dječija književnost" },
            new Category { Name = "Biografija" });
        await db.SaveChangesAsync();

        var cities = await db.Cities.ToDictionaryAsync(c => c.Name, c => c.Id);

        db.Publishers.AddRange(
            new Publisher { Name = "Svjetlost", CityId = cities["Sarajevo"] },
            new Publisher { Name = "Buybook", CityId = cities["Sarajevo"] },
            new Publisher { Name = "Zora", CityId = cities["Zagreb"] },
            new Publisher { Name = "Laguna", CityId = cities["Beograd"] });
        await db.SaveChangesAsync();
    }
}