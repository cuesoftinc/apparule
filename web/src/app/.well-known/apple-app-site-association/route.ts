// Universal links (R32): shared post, reel, profile, story and event paths open in the app.
export const dynamic = "force-static";

export function GET() {
  return Response.json({
    applinks: {
      details: [
        {
          appIDs: ["NRV8VYHXC8.io.cuesoft.apparule"],
          components: [
            { "/": "/p/*" },
            { "/": "/reels/*" },
            { "/": "/u/*" },
            { "/": "/stories/*" },
            { "/": "/e/*" },
          ],
        },
      ],
    },
  });
}
