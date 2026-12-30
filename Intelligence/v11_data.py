"""V11 training boundaries. Keep test membership out of both fitting stages."""
from dataset import ROOT
import v7_data
import v10_data

V11 = ROOT / "V11"


def load(split):
    return v7_data.load(split, V11)


def training(extra=True):
    return v10_data.training() + (load("train") if extra else [])


def development():
    return v10_data.development() | {"publicDev11": load("dev")}
