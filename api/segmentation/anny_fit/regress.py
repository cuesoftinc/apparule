"""A small multi-output MLP ensemble: trained with torch, applied with numpy (so the estimator's direct path needs no torch).

Inputs are standardised; targets are standardised per column and a NaN target is simply left out of the loss, so one network learns the
women's 18 and the men's 14 measures together. The weights are plain arrays saved with `np.savez`, no pickle.
"""

from dataclasses import dataclass, field
from pathlib import Path

import numpy as np


def _gelu(x: np.ndarray) -> np.ndarray:
    return 0.5 * x * (1.0 + np.tanh(0.7978845608 * (x + 0.044715 * x**3)))


@dataclass
class MLPEnsemble:
    x_mean: np.ndarray
    x_std: np.ndarray
    y_mean: np.ndarray
    y_std: np.ndarray
    members: list[list[tuple[np.ndarray, np.ndarray]]] = field(default_factory=list)  # per member, per layer: (weight (in, out), bias (out,))

    def predict_members(self, x: np.ndarray) -> np.ndarray:
        """Every member's prediction: (members, rows, outputs), or (members, outputs) for a single row given as a vector."""
        single = np.ndim(x) == 1
        x = (np.atleast_2d(x) - self.x_mean) / self.x_std
        outs = []
        for layers in self.members:
            h = x
            for i, (w, b) in enumerate(layers):
                h = h @ w + b
                if i < len(layers) - 1:
                    h = _gelu(h)
            outs.append(h * self.y_std + self.y_mean)
        out = np.stack(outs)
        return out[:, 0] if single else out

    def predict(self, x: np.ndarray) -> np.ndarray:
        return self.predict_members(np.atleast_2d(x)).mean(axis=0)

    def save(self, path: Path) -> None:
        arrays = {"x_mean": self.x_mean, "x_std": self.x_std, "y_mean": self.y_mean, "y_std": self.y_std, "n_members": np.array(len(self.members))}
        for m, layers in enumerate(self.members):
            for i, (w, b) in enumerate(layers):
                arrays[f"w_{m}_{i}"], arrays[f"b_{m}_{i}"] = w, b
        np.savez_compressed(path, **arrays)

    @classmethod
    def load(cls, path: Path) -> "MLPEnsemble":
        z = np.load(path, allow_pickle=False)
        members = []
        for m in range(int(z["n_members"])):
            layers, i = [], 0
            while f"w_{m}_{i}" in z:
                layers.append((z[f"w_{m}_{i}"], z[f"b_{m}_{i}"]))
                i += 1
            members.append(layers)
        return cls(z["x_mean"], z["x_std"], z["y_mean"], z["y_std"], members)


def train_mlp(
    x: np.ndarray,
    y: np.ndarray,
    hidden: tuple[int, ...] = (384, 384),
    members: int = 5,
    epochs: int = 150,
    lr: float = 2e-3,
    weight_decay: float = 1e-3,
    dropout: float = 0.1,
    input_noise: float = 0.05,
    batch: int = 128,
    seed: int = 0,
    log=None,
    val: tuple[np.ndarray, np.ndarray] | None = None,
) -> MLPEnsemble:
    """Fit an ensemble to (x, y); NaN entries of y are ignored. `val` is only for the log."""
    import torch

    torch.set_num_threads(max(1, torch.get_num_threads()))
    x_mean, x_std = x.mean(axis=0), x.std(axis=0) + 1e-6
    y_mean, y_std = np.nanmean(y, axis=0), np.nanstd(y, axis=0) + 1e-6
    xt = torch.tensor((x - x_mean) / x_std, dtype=torch.float32)
    yn = (y - y_mean) / y_std
    present = torch.tensor(~np.isnan(yn), dtype=torch.float32)
    yt = torch.tensor(np.nan_to_num(yn), dtype=torch.float32)
    ens = MLPEnsemble(x_mean, x_std, y_mean, y_std)
    for m in range(members):
        torch.manual_seed(seed * 1000 + m)
        dims = [x.shape[1], *hidden, y.shape[1]]
        layers: list = []
        for i in range(len(dims) - 1):
            layers.append(torch.nn.Linear(dims[i], dims[i + 1]))
            if i < len(dims) - 2:
                layers += [torch.nn.GELU(), torch.nn.Dropout(dropout)]
        net = torch.nn.Sequential(*layers)
        opt = torch.optim.AdamW(net.parameters(), lr=lr, weight_decay=weight_decay)
        steps = epochs * int(np.ceil(len(xt) / batch))
        sched = torch.optim.lr_scheduler.OneCycleLR(opt, max_lr=lr, total_steps=steps)
        gen = torch.Generator().manual_seed(seed * 1000 + m)
        for epoch in range(epochs):
            net.train()
            order = torch.randperm(len(xt), generator=gen)
            for k in range(0, len(xt), batch):
                idx = order[k : k + batch]
                xb = xt[idx] + input_noise * torch.randn(len(idx), xt.shape[1], generator=gen)
                loss = (torch.nn.functional.smooth_l1_loss(net(xb), yt[idx], reduction="none", beta=0.5) * present[idx]).sum() / present[idx].sum().clamp(min=1)
                opt.zero_grad()
                loss.backward()
                opt.step()
                sched.step()
            if log and (epoch + 1) % 25 == 0:
                log(f"  member {m} epoch {epoch + 1} train loss {loss.item():.4f}")
        net.eval()
        linear = [mod for mod in net if isinstance(mod, torch.nn.Linear)]
        ens.members.append([(mod.weight.detach().numpy().T.astype(np.float64), mod.bias.detach().numpy().astype(np.float64)) for mod in linear])
        if val is not None and log:
            err = np.nanmean(np.abs(ens.predict(val[0]) - val[1]), axis=0)
            log(f"  after member {m}: validation mean abs error over outputs {np.nanmean(err):.3f}")
    return ens
