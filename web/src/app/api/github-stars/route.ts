// The star count of the repository, asked of GitHub on the server and kept for an hour, so a visitor's browser never calls GitHub itself.
import { githubRepo } from "@/models/repositories/github-repo";

export async function GET() {
  const stars = await githubRepo.stars();
  return Response.json(stars === null ? {} : { stargazers_count: stars }, {
    headers: {
      "Cache-Control": "public, s-maxage=3600, stale-while-revalidate=86400",
    },
  });
}
